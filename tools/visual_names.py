"""Place game-generated labels on the visual globe, without changing map positions."""

# EU4 1.37.5 mapname vertices cannot sample the terrain displacement atlas.
# Approximate visual_focus.make in native map units (X east, Z north).
# The constant +188 X bias cancels when subtracting the camera displacement.
# Fit: cubic latitude trends for each side of the Atlantic, then smooth
# residuals weighted at the 3272 town anchors and a coarse ocean grid.
_TREND = (
    (31.1369175, -285.4884656),
    (-144.4548578, 329.6606038),
    (130.3195068, 1290.2980326),
    (12.3045993, -1194.3312463),
    (-11.4585479, -56.2939288),
    (9.0501206, -150.4330060),
    (-95.7346918, -120.8447713),
    (66.9892440, 201.4319762),
)
# centre UV, half-maximum radii UV, displacement XZ
_REGIONS = (
    (0.5905820, 0.4871281, 0.0284833, 0.1000123, -20.3190430, 4.7106941),
    (0.4914825, 0.0033200, 0.3857850, 0.1469949, 62.2955514, -331.6945569),
    (0.7419694, 0.0823507, 0.0878226, 0.2267490, 182.1702874, -19.3560114),
    (0.7535598, 0.0533107, 0.1022690, 0.2886240, -249.2718309, -5.1411076),
    (0.8225041, 0.3919134, 0.1215877, 0.3129069, 8.5401745, -253.8674770),
    (0.8610047, 0.3007909, 0.0436636, 0.1327999, -100.6391527, -124.8095710),
    (0.9428380, 0.1603534, 0.0374340, 0.1365888, 69.4957838, 83.5288501),
    (0.9678214, 0.2645296, 0.0759445, 0.3537725, -158.7573862, -314.6005563),
    (0.9149279, 0.8969187, 0.0415021, 0.1284628, 44.8271107, -20.8976627),
    (0.8190281, 0.9030409, 0.0400968, 0.1281025, -44.7187392, -27.6436477),
    (0.8517912, 0.3689313, 0.2245792, 0.4026893, 22.9362248, 677.1384279),
    (0.0754524, 0.5054207, 0.1426361, 0.4998550, 141.2900806, 137.1896514),
    (0.3480985, 0.6921596, 0.2365367, 0.3963571, 64.9144367, -38.7420077),
    (0.0076731, 0.4214652, 0.4176414, 0.4575348, -102.3711813, 324.8775691),
    (0.3914150, 0.8762122, 0.0739020, 0.1135975, -49.3331211, 70.4886632),
    (0.1493859, 0.8645800, 0.0638494, 0.1409041, 59.9911100, 267.8019807),
    (0.4529712, 0.4544961, 0.1361566, 0.4607351, -24.4743782, 220.6310558),
    (0.1130167, -0.0007432, 0.0900623, 0.3576899, -169.5999645, -346.9786962),
    (0.3906256, 0.9859647, 0.0296183, 0.9221786, 13.2676965, 68.6706687),
    (0.4247831, 0.8684083, 0.0612508, 0.1409087, 22.7008761, -177.0183095),
    (0.3582528, 0.3756128, 0.0552562, 1.0252003, 14.7490454, -56.7954794),
    (0.5596176, 0.0032900, 0.0254221, 0.0488684, 20.2823146, -62.3730430),
    (0.5941312, 1.0043767, 0.0821367, 0.1492958, 5.0555767, 46.5005781),
    (0.9967737, 0.9478184, 0.0460830, 0.0939277, -21.2520397, -100.4705960),
    (0.4440053, 0.0558049, 0.0190377, 0.0400853, 4.0324077, -34.9603706),
    (0.8738697, 0.3042892, 0.0471629, 0.1564593, 94.6750667, 144.6913769),
    (0.3955363, 0.6260384, 0.0316196, 0.1162579, -9.9144768, -91.2456632),
    (0.1339157, 0.8269913, 0.0902581, 0.2002352, -90.6713278, -260.5025138),
    (0.9787538, 0.4006978, 0.0638842, 0.3298254, 113.9650405, 198.3372320),
    (0.4879391, -0.0077021, 0.2626466, 0.1621531, -127.1994447, 264.5075678),
    (0.1298753, 0.0589706, 0.0754190, 0.2139654, 73.0008193, 254.8458253),
    (-0.0069749, 0.9589932, 0.1704064, 0.1043442, -33.7866685, -129.3684371),
)


def _vector(values):
    return "float4(" + ", ".join(f"{v:.7f}f" for v in values) + ")"


def _fit_code():
    terms = []
    for i, region in enumerate(("base", "americas")):
        x, z = zip(*_TREND[4*i:4*i+4])
        terms.append(f"    float2 {region} = float2(dot(poly, {_vector(x)}), dot(poly, {_vector(z)}));")
    terms.append("    float2 shift = base + americas * west;")
    # Evaluate four smooth local corrections at once on SM3.
    for i in range(0, len(_REGIONS), 4):
        cx, cy, rx, ry, dx, dz = zip(*_REGIONS[i:i+4])
        terms.append(f"""    {{
        float4 du = (uv.x - {_vector(cx)}) * {_vector(1/r for r in rx)};
        float4 dv = (uv.y - {_vector(cy)}) * {_vector(1/r for r in ry)};
        float4 weight = exp2(-(du*du + dv*dv));
        shift += float2(dot(weight, {_vector(dx)}), dot(weight, {_vector(dz)}));
    }}""")
    return "\n".join(terms)


_HELPERS = """
    // Invert the visual chart on the lettering pass only. The original
    // vertex remains the authoritative position for fog and discovery.
    float2 CMG_NameShift(float2 xz)
    {
        float2 uv = float2(frac(xz.x/MAP_SIZE_X), saturate(1.0f - xz.y/MAP_SIZE_Y));
        float h = uv.y - 0.35f;
        float4 poly = float4(1.0f, h, h*h, h*h*h);
        float west = smoothstep(0.0f, 1.0f, (uv.x-0.003f-0.075f*uv.y)*11.0f)
                   * smoothstep(0.0f, 1.0f, (0.458f-uv.x)*12.0f);
FIT_CODE
        return shift;
    }

    float3 CMG_NamePosition(float3 original)
    {
        float a = AG_Amount();
        if (a <= 0.0f) return original;
        float2 localShift = CMG_NameShift(original.xz);
        float2 viewShift = CMG_NameShift(AG_Focus().xz);
        // Match both transitions in CMG_Chart. At full curvature the
        // longitude follows the camera, but latitude is geographic.
        float2 chartShift = lerp(localShift, viewShift, smoothstep(0.0f, 0.86f, a));
        chartShift.y *= 1.0f - smoothstep(0.35f, 1.0f, a);
        original.xz += localShift - chartShift;
        return original;
    }

"""


_MASK = """// Map fonts can store a translucent grey shadow in the same
        // texture as the dark strokes. Alpha alone turns both into ink.
        float CMG_NameMask(float4 glyph, float separation)
        {
            float grey = dot(glyph.rgb, float3(0.299f, 0.587f, 0.114f));
            float shadow = smoothstep(0.06f, 0.48f, grey);
            return glyph.a * (1.0f - 0.94f * separation * shadow);
        }

        """

_INK = """// The day/night boundary moves through countries. Keep ink dark on
            // both sides. A fine warm keyline separates dark ink from deep
            // country colours, with stronger coverage on the globe.
            float globe = AG_MaterialAmount();
            float outline = lerp(0.55f,1.0f,globe);
            {
                // Measure UV per screen pixel in units of the 1024-wide stock
                // atlas. Dense CJK sheets use much smaller UVs per glyph.
                // Keep the original weight on the flat map and ease back to
                // it when small or foreshortened strokes merge with the shadow.
                float2 dx = ddx(v.vTexCoord);
                float2 dy = ddy(v.vTexCoord);
                float footprint = 1024.0f*sqrt(max(dot(dx,dx),dot(dy,dy)));
                float separation = globe*(1.0f-smoothstep(0.65f,1.60f,footprint));

                // Reuse the four outline taps as a rotated subpixel grid
                // for sharp strokes, including font sheets with no mipmaps.
                float2 du = lerp(dx*0.85f, dx*0.375f + dy*0.125f, separation);
                float2 dv = lerp(dy*0.85f, dy*0.375f - dx*0.125f, separation);
                float4 taps;
                taps.x = CMG_NameMask(tex2D(DiffuseTexture,v.vTexCoord+du),separation);
                taps.y = CMG_NameMask(tex2D(DiffuseTexture,v.vTexCoord-du),separation);
                taps.z = CMG_NameMask(tex2D(DiffuseTexture,v.vTexCoord+dv),separation);
                taps.w = CMG_NameMask(tex2D(DiffuseTexture,v.vTexCoord-dv),separation);
                float rim = max(max(taps.x,taps.y),max(taps.z,taps.w));
                float mask = CMG_NameMask(vSample,separation);
                mask = lerp(mask,dot(taps,float4(0.25f,0.25f,0.25f,0.25f)),0.8f*separation);
                float coverage = mask*(1.7f-0.7f*mask);
                float halo = rim*(1.0f-coverage)*0.57f;
                float opacity = coverage+halo;
                float3 ink = float3(0.048f,0.037f,0.032f);
                float3 paper = float3(0.85f,0.80f,0.70f);
                float3 outlined = (ink*coverage+paper*halo)/max(opacity,0.00001f);
                vSample = lerp(vSample,float4(outlined,opacity),outline);
            }
            """


def patch(shader: str) -> str:
    # Change coverage before EU4's per-name fade, occlusion and TI mask.
    opacity = next(line for line in shader.splitlines() if "vSample.a *= vTargetOpacity_Fade.x" in line)
    night = shader[shader.index("float agNight="):shader.index("return vSample;")]
    changes = [
        ("\t\tVS_OUTPUT main( const VS_INPUT v )", _HELPERS.replace("FIT_CODE", _fit_code()) +
         "    VS_OUTPUT main( const VS_INPUT v )"),
        ("float vAGVisibility : TEXCOORD2;", "float vAGVisibility : TEXCOORD2;\n    float3 vChartPos : TEXCOORD3;"),
        ("Out.vAGVisibility = AG_Visibility( vPos.xyz );",
         """vPos.xyz = CMG_NamePosition(vPos.xyz);
            Out.vChartPos = vPos.xyz;
            Out.vAGVisibility = AG_Visibility( vPos.xyz );"""),
        ("AG_MoonOverlayVisibility(v.vPrepos)", "AG_MoonOverlayVisibility(v.vChartPos)"),
        ("float4 main( VS_OUTPUT v )", _MASK + "float4 main( VS_OUTPUT v )"),
        (opacity, "            " + _INK + opacity.strip()),
        (night, ""),
    ]
    for old, new in changes:
        if shader.count(old) != 1:
            raise ValueError(f"Unexpected mapname shader around {old}")
        shader = shader.replace(old, new)
    return shader
