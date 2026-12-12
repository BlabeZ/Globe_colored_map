"""Fit the installed WGS84 Mercator map to True Globe's forward and ray shaders."""
import math
from pathlib import Path
import re


WIDTH, HEIGHT = 3840, 2816
ECCENTRICITY = 0.08181919084262149
RADIUS = WIDTH / (2 * math.pi)
# Coastline calibration (Barbados, the eastern tip of Brazil and western Senegal).
GREENWICH_X = 167.5 / 360 * WIDTH


def _isometric(radians):
    return (math.asinh(math.tan(radians))
            - ECCENTRICITY * math.atanh(ECCENTRICITY * math.sin(radians)))


# The northern map edge is 85 N, checked against islands in the Arctic.
EQUATOR_Z = HEIGHT - RADIUS * _isometric(math.radians(85))


def latitude_to_z(latitude_deg):
    if abs(latitude_deg) == 90:
        return math.copysign(math.inf, latitude_deg)
    if not -90 < latitude_deg < 90:
        raise ValueError(f"Invalid latitude {latitude_deg}")
    return EQUATOR_Z + RADIUS * _isometric(math.radians(latitude_deg))


def z_to_latitude(northing):
    merc = (northing - EQUATOR_Z) / RADIUS
    phi = 2 * math.atan(math.exp(merc)) - math.pi / 2
    for _ in range(6):
        phi = 2 * math.atan(math.exp(merc + ECCENTRICITY *
                       math.atanh(ECCENTRICITY * math.sin(phi)))) - math.pi / 2
    return math.degrees(phi)


# These odd rational functions approximate the WGS84 pair within |psi| <= 3.25.
# With float shader arithmetic the maximum native-northing error is below
# 0.03 map pixels. Avoiding trig and iterative inversion matters for ps_3_0.
# Beyond that domain the derivative at the endpoint continues to a finite pole.
METRIC = """
// Mercator coordinates use the affine pixel metric in flat mode and the WGS84
// latitude in globe mode. Keeping the division by bend implicit avoids 0/0.
static const float AG_EQUATOR_Z = @EQUATOR@f;
float AG_Metric(float z, float a)
{
    float gain = lerp(0.9933056200f, 1.0f, a);
    float h = (z - AG_EQUATOR_Z) * gain / AG_BaseRadius();
    float t = a * h;
    if (abs(t) > 3.25f)
        return h * 0.07692035677f + sign(t) * 1.243811831f / max(a, 0.0000001f);
    float s = t*t;
    float p = ((0.000246026419f*s + 0.02980111334f)*s + 0.4017063386f)*s + 1.006739497f;
    float q = ((0.002605149629f*s + 0.08240428221f)*s + 0.5701809701f)*s + 1.0f;
    return h*p/q;
}

float AG_Northing(float metric, float a)
{
    float t = a * metric;
    float h;
    if (abs(t) > 1.493802990f)
        h = (metric - sign(t) * 1.243811831f / max(a, 0.0000001f)) / 0.07692035677f;
    else
    {
        float s = t*t;
        float p = ((-0.003449532516f*s + 0.1244728442f)*s - 0.6819595181f)*s + 0.9933056200f;
        float q = ((-0.01805639257f*s + 0.2276935941f)*s - 0.8553965325f)*s + 1.0f;
        h = metric*p/q;
    }
    return AG_EQUATOR_Z + h * AG_BaseRadius() / lerp(0.9933056200f, 1.0f, a);
}

float AG_ChartLatitude(float northing)
{
    return AG_Metric(northing, 1.0f);
}
""".strip().replace("@EQUATOR@", f"{EQUATOR_Z:.9f}")


ATLAS_LATITUDE = """
float AG_AtlasLatitude(float3 flat)
{
    if (flat.z >= 0.0f && flat.z <= MAP_SIZE_Y)
        return AG_ChartLatitude(flat.z);
    float a = AG_Amount();
    float edge = flat.z < 0.0f ? 0.0f : MAP_SIZE_Y;
    float side = flat.z < 0.0f ? -1.0f : 1.0f;
    float edgeLatitude = flat.z < 0.0f ? AG_LATITUDE_SOUTH*AG_DEGREES : AG_LATITUDE_NORTH*AG_DEGREES;
    float edgeMetric = AG_Metric(edge, a);
    float physicalEdge = AG_ViewLatitude() + a*(edgeMetric - AG_Metric(AG_Focus().z, a));
    float anglePastEdge = side*a*(AG_Metric(flat.z, a) - edgeMetric);
    float fraction = saturate(anglePastEdge / max(0.5f*AG_PI - side*physicalEdge, 0.000001f));
    return lerp(edgeLatitude, side*0.5f*AG_PI, fraction);
}
""".strip()


def _once(source, marker, replacement):
    if source.count(marker) != 1:
        raise ValueError(f"True Globe shader signature changed: {marker!r}")
    return source.replace(marker, replacement)


def _section(source, start, end, value):
    start_at = source.index(start)
    end_at = source.index(end, start_at + len(start))
    return source[:start_at] + value + "\n\n" + source[end_at:]


def _globe(source):
    source = _once(source, "// An artistic chart for EU4's cropped world, not a geodetic reconstruction.",
                   "// WGS84 Mercator native crop; angles are north-positive.")
    source = _once(source, "AG_LATITUDE_SOUTH = -60.0f", f"AG_LATITUDE_SOUTH = {z_to_latitude(0):.8f}f")
    source = _once(source, "AG_LATITUDE_NORTH = 80.0f", "AG_LATITUDE_NORTH = 85.0f")
    source = _section(source, "float AG_ChartLatitude(", "// Use the native world copy", METRIC)
    source = _section(source, "float AG_AtlasLatitude(", "float3 AG_AtlasNormal(", ATLAS_LATITUDE)
    # The native linear camera tilt can bend the 85 N map edge through the
    # physical pole on the way to globe mode. Ease the temporary tilt earlier.
    source = _once(source, "(1.0f-a)*polarFocus*safeLatitude",
                   "(1.0f-a)*(1.0f-a)*polarFocus*safeLatitude")
    source = _once(source, "float2 AG_UpperAtlasUV(", "float2 AG_UpperAtlasNormalizedUV(")
    source = _once(source, "return uv;\n}", """return uv;
}
float2 AG_UpperAtlasUV(float2 paddedUV)
{
    return AG_UpperAtlasNormalizedUV(paddedUV / float2(MAP_POW2_X, MAP_POW2_Y));
}""")
    source = _once(source, "( mapXZ.y - focus.z ) * AG_ChartScale( a )",
                   "(AG_Metric(mapXZ.y,a) - AG_Metric(focus.z,a))")
    source = _once(source, "float deltaLatitude=a*((flat.z-focus.z)*AG_ChartScale(a)+AG_ViewRotationArc());",
                   "float arc = AG_Metric(flat.z,a) - AG_Metric(focus.z,a);\n    float deltaLatitude=a*arc;")
    source = _once(source, "((flat.z-focus.z)*(AG_BaseRadius()*AG_ChartScale(a))+AG_BaseRadius()*AG_ViewRotationArc())",
                   "(AG_BaseRadius()*arc)")
    source = _once(source, "focus.z + deltaLatitudeScale / (AG_BaseRadius() * AG_ChartScale(a))",
                   "AG_Northing(AG_Metric(focus.z,a) + deltaLatitudeScale/AG_BaseRadius(),a)")
    return _once(source, "focus.z+(deltaLatitude/a-AG_ViewRotationArc())/AG_ChartScale(a)",
                 "AG_Northing(AG_Metric(focus.z,a) + deltaLatitude/a,a)")


def _materials(source):
    source = _section(source, "// distance: outward native-chart distance", "float AG_ExteriorChartBlend(",
                      "float AG_SurfaceLatitude(float3 flat)\n{\n    return AG_AtlasLatitude(flat);\n}")
    source = _once(source, "(latitude/AG_DEGREES-AG_LATITUDE_SOUTH)*MAP_SIZE_Y/(AG_LATITUDE_NORTH-AG_LATITUDE_SOUTH)",
                   "AG_Northing(latitude,1.0f)")
    return _once(source, "a*AG_ChartScale(a)*(flat.z-focusZ)",
                 "a*(AG_Metric(flat.z,a)-AG_Metric(focusZ,a))")


def apply(globe: Path, mercator: Path, output: Path):
    """Patch True Globe's already-composed shaders in the build directory."""
    default_map = (mercator / "map/default.map").read_text(encoding="utf-8-sig")
    sizes = dict(re.findall(r"^\s*(width|height)\s*=\s*(\d+)", default_map, re.MULTILINE))
    if sizes != {"width": str(WIDTH), "height": str(HEIGHT)}:
        raise ValueError(f"The calibrated Mercator crop expects {WIDTH}x{HEIGHT}, found {sizes}")
    for name, edit in (("aether_globe.fxh", _globe), ("aether_materials.fxh", _materials),
                       ("tree.shader", lambda s: _once(s, "AG_UpperAtlasUV( uv )", "AG_UpperAtlasNormalizedUV( uv )"))):
        target = output / "gfx/FX" / name
        donor = target if target.is_file() else globe / "gfx/FX" / name
        result = edit(donor.read_text(encoding="utf-8-sig"))
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(result, encoding="utf-8")
