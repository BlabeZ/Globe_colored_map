Includes = { "aether_user_settings.fxh" "aether_sampling.fxh" }

Code
[[
#ifndef AETHER_GLOBE_CORE
#define AETHER_GLOBE_CORE

// Aether Globe: original analytic rendering projection.
// Include constants.fxh and standardfuncsgfx.fxh before this file.
// Rendering only: this does not change the engine's province picking.
static const float AG_PI = 3.141592653589793f;
static const float AG_ZOOM_START = 400.0f;
static const float AG_ZOOM_END = 1460.0f;
static const float AG_WATER_LEVEL = 19.0f;
static const float AG_SHEET_EXPANSION = 3.0f;
// Sentinel for legacy radius helpers; active forward/ray maps use the exact a=0 limit.
static const float AG_PLANAR_EPSILON = 0.00001f;
// WGS84 Mercator native crop; angles are north-positive.
static const float AG_LATITUDE_SOUTH = -64.57667776f;
static const float AG_LATITUDE_NORTH = 85.0f;
static const float AG_DEGREES = AG_PI / 180.0f;

#ifdef PIXEL_SHADER
// Keep native seasonal samples inside the atlas's upper image, including the
// two mip levels used by ordinary trilinear filtering (LOD range 0..8).
float2 AG_UpperAtlasNormalizedUV( float2 uv )
{
    uv.y *= 0.5f;
    float2 texelSize = float2( AG_ATLAS_WIDTH, AG_ATLAS_HEIGHT );
    float2 gradientX = ddx( uv ) * texelSize;
    float2 gradientY = ddy( uv ) * texelSize;
    float footprintSquared = max( dot( gradientX, gradientX ), dot( gradientY, gradientY ) );
    float lod = clamp( 0.5f * log2( max( 1.0f, footprintSquared ) ), 0.0f, AG_ATLAS_MAX_LOD );
    float guard = exp2( ceil( lod ) ) * ( 0.5f / AG_ATLAS_HEIGHT );
    uv.y = clamp( uv.y, guard, 0.5f - guard );
    return uv;
}
float2 AG_UpperAtlasUV(float2 paddedUV)
{
    return AG_UpperAtlasNormalizedUV(paddedUV / float2(MAP_POW2_X, MAP_POW2_Y));
}
#endif

// Retain the complete native terrain, water and borders through regional
// zoom. A short flat interval hands ownership to the globe before any bend.
float AG_MaterialAmount()
{
    if ( vCamLookAtDir.y >= -0.001f )
        return 0.0f;
    float t=saturate((vCamPos.y-340.0f)/(AG_ZOOM_START-340.0f));
    return t*t*t*(t*(6.0f*t-15.0f)+10.0f);
}

// Match appearance to the short native-pass handoff. Do not retain a broad
// native-colour-only stage after native water, borders and details disappear.
float AG_OrbitalAppearanceAmount()
{
    return AG_MaterialAmount();
}

float AG_DetailVisibility()
{
    return 1.0f-AG_MaterialAmount();
}

// Decide pass ownership from the shared camera constant directly. Recomputing
// a smoothstep and comparing its tiny result with zero can differ across stages.
bool AG_UseGlobeProjection()
{
    return vCamLookAtDir.y < -0.001f && vCamPos.y > AG_ZOOM_START;
}

float AG_Amount()
{
    if ( vCamLookAtDir.y >= -0.001f )
        return 0.0f;
    // Retain a clearly curved surface at regional zoom. The rational gain
    // shifts the visible flattening closer in, with zero endpoint slopes.
    float t = saturate((vCamPos.y-AG_ZOOM_START)/(AG_ZOOM_END-AG_ZOOM_START));
    float progress=t*t*(3.0f-2.0f*t);
    return saturate(progress/((1.0f/6.0f)+(5.0f/6.0f)*progress));
}

// Fade gameplay decoration as the orbital view becomes a natural planet.
// The original near map remains fully opaque and keeps its normal UI meaning.
float AG_MapInformationVisibility()
{
    return 1.0f-smoothstep(0.12f,0.68f,AG_Amount());
}

// Native border ribbons interpolate between projected vertices. Replace them
// with ray-aligned material contours before any bend, rather than displaying
// a second, independently interpolated coastline on top of the surface.
float AG_NativeBorderVisibility()
{
    return 1.0f-AG_MaterialAmount();
}

// Keep the native seabed below the native water during the material handoff.
// Flattening both to exactly 19 creates coincident depth surfaces.
float3 AG_FlatMapPosition( float3 flat )
{
    float targetHeight = clamp( flat.y, AG_WATER_LEVEL - 2.0f, AG_WATER_LEVEL );
    return float3( flat.x, lerp( flat.y, targetHeight, AG_MaterialAmount() ), flat.z );
}

float AG_BaseRadius()
{
    return MAP_SIZE_X / ( 2.0f * AG_PI );
}

float3 AG_Focus()
{
    float down = min( vCamLookAtDir.y, -0.001f );
    float distanceToGround = ( AG_WATER_LEVEL - vCamPos.y ) / down;
    float3 focus = vCamPos + vCamLookAtDir * distanceToGround;
    focus.y = AG_WATER_LEVEL;
    return focus;
}

// Radius of the current bend. At zero curvature the finite sentinel is unused.
float AG_Radius()
{
    return AG_BaseRadius() / max( AG_Amount(), AG_PLANAR_EPSILON );
}

// At full curvature the native focus is the visible disk center, even when
// the engine camera is pitched. At zero curvature the tangent is world-up.
float3 AG_TangentNormal()
{
    float3 towardCamera = normalize( vCamPos - AG_Focus() );
    return normalize( lerp( float3( 0.0f, 1.0f, 0.0f ), towardCamera, AG_Amount() ) );
}

float3 AG_FromTangent( float3 localVector )
{
    float3 tangent = AG_TangentNormal();
    float3 east = normalize( cross( tangent, float3( 0.0f, 0.0f, 1.0f ) ) );
    float3 north = cross( east, tangent );
    return east * localVector.x + tangent * localVector.y + north * localVector.z;
}

float3 AG_ToTangent( float3 worldVector )
{
    float3 tangent = AG_TangentNormal();
    float3 east = normalize( cross( tangent, float3( 0.0f, 0.0f, 1.0f ) ) );
    float3 north = cross( east, tangent );
    return float3( dot( worldVector, east ), dot( worldVector, tangent ), dot( worldVector, north ) );
}

float3 AG_Center()
{
    return AG_Focus() - AG_TangentNormal() * AG_Radius();
}

// Mercator coordinates use the affine pixel metric in flat mode and the WGS84
// latitude in globe mode. Keeping the division by bend implicit avoids 0/0.
static const float AG_EQUATOR_Z = 906.374389715f;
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

// Use the native world copy nearest the focus, keeping the partially bent
// chart's cut on its far side rather than at the fixed map seam x=0.
float AG_LongitudeDelta( float mapX )
{
    float dx = mapX - AG_Focus().x;
    return dx - floor( dx / MAP_SIZE_X + 0.5f ) * MAP_SIZE_X;
}

// Amount-independent coordinates for seamless 3D procedural material noise.
float3 AG_GeographicNormal( float3 flat )
{
    float longitude = flat.x * ( 2.0f * AG_PI / MAP_SIZE_X );
    float latitude = clamp( AG_ChartLatitude( flat.z ), -AG_PI * 0.5f, AG_PI * 0.5f );
    float cl = cos( latitude );
    return float3( cl * cos( longitude ), sin( latitude ), cl * sin( longitude ) );
}

float AG_ViewLatitude();
float AG_LongitudeDenominator();

// Atlas latitude in radians. Preserve native coordinates inside the crop;
// distribute each missing polar chart over the remaining physical sphere.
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

float3 AG_AtlasNormal( float3 flat )
{
    float longitude = flat.x * ( 2.0f * AG_PI / MAP_SIZE_X );
    float latitude = AG_AtlasLatitude( flat );
    float cl = cos( latitude );
    return float3( cl * cos( longitude ), sin( latitude ), cl * sin( longitude ) );
}

// The same geographic focus stays under the camera throughout the bend.
// A temporary orbit displaced it vertically and then returned it later.
float AG_ViewRotationArc()
{
    return 0.0f;
}

// Shared by surface projection, inverse rays and both physical ice paths.
float AG_ViewLatitude()
{
    float a=AG_Amount();
    float focusLatitude=AG_ChartLatitude(AG_Focus().z)-AG_ViewRotationArc();
    float safeLatitude=clamp(focusLatitude,AG_LATITUDE_SOUTH*AG_DEGREES,AG_LATITUDE_NORTH*AG_DEGREES);
    float polarFocus=smoothstep(45.0f,75.0f,abs(safeLatitude)/AG_DEGREES);
    return a*focusLatitude+(1.0f-a)*(1.0f-a)*polarFocus*safeLatitude;
}

// The denominator gives the correct flat metric even when the polar
// tangent keeps its physical latitude. ell=a/denominator never exceeds 1.
float AG_LongitudeDenominator()
{
    float focusLatitude=AG_ChartLatitude(AG_Focus().z)-AG_ViewRotationArc();
    float safeLatitude=clamp(focusLatitude,AG_LATITUDE_SOUTH*AG_DEGREES,AG_LATITUDE_NORTH*AG_DEGREES);
    float polarFocus=smoothstep(45.0f,75.0f,abs(safeLatitude)/AG_DEGREES);
    float flatMetric=cos(polarFocus*safeLatitude);
    float a=AG_Amount();
    // A squared metric blend avoids the first-order polar squeeze of the
    // former linear blend. denominator >= a keeps the chart from wrapping
    // more than once; forward vertices and inverse rays use this same value.
    return sqrt(lerp(flatMetric*flatMetric,1.0f,a*a));
}

// x = relative longitude, y = latitude, z = latitude at the tangent point.
float3 AG_Angles( float2 mapXZ )
{
    float a = AG_Amount();
    float3 focus = AG_Focus();
    float originLatitude = AG_ViewLatitude();
    return float3( a * AG_LongitudeDelta( mapXZ.x ) / (AG_BaseRadius()*AG_LongitudeDenominator()),
        originLatitude + a * (AG_Metric(mapXZ.y,a) - AG_Metric(focus.z,a)),
        AG_ViewLatitude() );
}

// Analytic ratios keep their finite limits when curvature tends to zero.
float AG_AtanUnit( float value )
{
    float reduced = value;
    float offset = 0.0f;
    if ( value > 0.414213562373095f )
    {
        reduced = (value - 1.0f) / (value + 1.0f);
        offset = AG_PI * 0.25f;
    }
    float square = reduced * reduced;
    float series = 1.0f + square * (-1.0f/3.0f + square * (1.0f/5.0f +
        square * (-1.0f/7.0f + square * (1.0f/9.0f + square * (-1.0f/11.0f +
        square * (1.0f/13.0f + square * (-1.0f/15.0f + square/17.0f)))))));
    return offset + reduced * series;
}

float AG_Atan2Stable( float y, float x )
{
    float ax = abs(x);
    float ay = abs(y);
    float value = min(ax,ay) / max(max(ax,ay),1.0e-30f);
    float angle = AG_AtanUnit(value);
    if ( ay > ax ) angle = AG_PI * 0.5f - angle;
    if ( x < 0.0f ) angle = AG_PI - angle;
    if ( y < 0.0f ) angle = -angle;
    return angle;
}

float AG_AtanRatio( float value )
{
    float square = value * value;
    if ( abs(value) < 0.1f )
        return 1.0f + square * (-1.0f/3.0f + square * (1.0f/5.0f +
            square * (-1.0f/7.0f + square * (1.0f/9.0f - square/11.0f))));
    return AG_Atan2Stable(value,1.0f) / value;
}

float AG_Sinc( float angle )
{
    float square = angle * angle;
    if ( abs(angle) < 0.1f )
        return 1.0f + square * (-1.0f/6.0f + square * (1.0f/120.0f - square/5040.0f));
    return sin(angle) / angle;
}

float3 AG_SurfaceNormal( float3 flat )
{
    if ( AG_Amount() <= 0.0f )
        return float3( 0.0f, 1.0f, 0.0f );
    float3 angles = AG_Angles( flat.xz );
    float longitude = angles.x;
    float latitude = angles.y;
    float latitude0 = angles.z;
    float cl = cos( latitude );
    float sl = sin( latitude );
    float c0 = cos( latitude0 );
    float s0 = sin( latitude0 );
    float3 localNormal = float3( cl * sin( longitude ),
        c0 * cl * cos( longitude ) + s0 * sl,
        c0 * sl - s0 * cl * cos( longitude ) );
    return normalize( AG_FromTangent( localNormal ) );
}

float3 AG_Surface( float3 flat )
{
    float a = AG_Amount();
    if ( a <= 0.0f )
        return float3( flat.x, lerp( flat.y, AG_WATER_LEVEL, AG_MaterialAmount() ), flat.z );
    float3 focus = AG_Focus();
    float3 angles = AG_Angles( flat.xz );
    float longitude = angles.x;
    float latitude = angles.y;
    float latitude0 = angles.z;
    float arc = AG_Metric(flat.z,a) - AG_Metric(focus.z,a);
    float deltaLatitude=a*arc;
    float halfLongitude = longitude * 0.5f * AG_Sinc( longitude * 0.5f );
    float halfLatitude = deltaLatitude * 0.5f * AG_Sinc( deltaLatitude * 0.5f );
    float longitudeSinc = AG_Sinc( longitude );
    // This branch has strictly positive curvature. Do not use the background
    // radius sentinel: clamping here would collapse latitude near the flat end.
    float radius = AG_BaseRadius() / a;
    // Half-angle forms keep the planar limit stable without subtracting R-R.
    float3 localDisplacement = float3(
        AG_LongitudeDelta( flat.x ) / AG_LongitudeDenominator() * cos( latitude ) * longitudeSinc,
        -2.0f * radius * ( halfLatitude * halfLatitude +
            cos( latitude0 ) * cos( latitude ) * halfLongitude * halfLongitude ),
        (AG_BaseRadius()*arc)*AG_Sinc(deltaLatitude) +
            radius * 2.0f * sin( latitude0 ) * cos( latitude ) * halfLongitude * halfLongitude );
    float3 surface = focus + AG_FromTangent( localDisplacement );
    // Native overlay elevation disappears continuously as the globe takes over.
    surface += AG_SurfaceNormal( flat ) * ( flat.y - AG_WATER_LEVEL ) * ( 1.0f - AG_MaterialAmount() );
    return surface;
}

float3 AG_Carrier( float3 flat, float height )
{
    float a = AG_Amount();
    if ( !AG_UseGlobeProjection() )
        return AG_FlatMapPosition( flat );
    float3 focus = AG_Focus();
    float expansion = lerp( 1.0f, AG_SHEET_EXPANSION, a );
    float carrierHeight = lerp( AG_FlatMapPosition(flat).y, height,
        smoothstep( 0.0f, 0.02f, a ) );
    float3 carrier = float3( focus.x + ( flat.x - focus.x ) * expansion,
        carrierHeight, focus.z + ( flat.z - focus.z ) * expansion );
    // The material is decoded from its screen ray, independently of tile UVs.
    // Extend only the boundary rows so the time-capable map pass also covers
    // sky around the planet when the native camera reaches a cropped pole.
    float edgePad = max(vCamPos.y,AG_BaseRadius())*4.0f*smoothstep(0.0f,0.05f,a);
    carrier.x += edgePad*(smoothstep(MAP_SIZE_X-64.0f,MAP_SIZE_X,flat.x)-
        (1.0f-smoothstep(0.0f,64.0f,flat.x)));
    carrier.z += edgePad*(smoothstep(MAP_SIZE_Y-64.0f,MAP_SIZE_Y,flat.z)-
        (1.0f-smoothstep(0.0f,64.0f,flat.z)));
    return carrier;
}

// The shared surface ray. A hit outside native north/south bounds is retained
// so the material pass can render ocean/ice there. Every geometric sphere hit
// returns native wrapped longitude; a map seam cannot become the backdrop.
bool AG_Ray( float3 carrier, out float3 flat, out float3 normal, out float3 hit )
{
    flat = float3( 0.0f, AG_WATER_LEVEL, 0.0f );
    normal = float3( 0.0f, 1.0f, 0.0f );
    hit = carrier;
    float3 direction = normalize( carrier - vCamPos );
    float a = AG_Amount();
    float3 focus = AG_Focus();
    if ( a <= 0.0f )
    {
        if ( direction.y >= -0.000001f )
            return false;
        hit = vCamPos + direction * ( ( AG_WATER_LEVEL - vCamPos.y ) / direction.y );
        flat = hit;
        flat.x = frac( flat.x / MAP_SIZE_X ) * MAP_SIZE_X;
        return true;
    }

    float curvature = a / AG_BaseRadius();
    float3 offset = vCamPos - focus;
    float3 tangent = AG_TangentNormal();
    // Surface equation: k*dot(P-F,P-F) + 2*dot(tangent,P-F) = 0.
    float b = curvature * dot( offset, direction ) + dot( tangent, direction );
    float c = curvature * dot( offset, offset ) + 2.0f * dot( tangent, offset );
    float discriminant = b * b - curvature * c;
#ifdef PIXEL_SHADER
    // Admit the outer half pixel and shade its tangent point. Compositing
    // uses the same analytic footprint, so no opaque halo is introduced.
    if(discriminant < -0.55f*max(fwidth(discriminant),0.0000001f)) return false;
#else
    if(discriminant < 0.0f) return false;
#endif
    float denominator = -b + sqrt( max( discriminant, 0.0f ) );
    if ( denominator <= 0.000001f )
        return false;
    float distanceToSurface = c / denominator;
    if ( distanceToSurface <= 0.0f )
        return false;
    hit = vCamPos + direction * distanceToSurface;
    normal = normalize( tangent + curvature * ( hit - focus ) );
    // Form the small normal components in the local basis directly. Projecting
    // a world-space unit normal back into it adds an O(float epsilon) error
    // which the old inverse divided by arbitrarily small curvature.
    float3 localOffset = AG_ToTangent( hit - focus );
    float3 localNormal = float3( curvature * localOffset.x,
        1.0f + curvature * localOffset.y, curvature * localOffset.z );

    float latitude0=AG_ViewLatitude();
    float s0 = sin( latitude0 );
    float c0 = cos( latitude0 );
    float equatorForward = localNormal.y * c0 - localNormal.z * s0;
    // Both angles are close to zero in the planar limit. Evaluate angle/k
    // as atan(t)/t times its finite linear scale, rather than dividing a small
    // transcendental result by a tiny curvature. No finite planar cutoff.
    if ( a < 0.01f && equatorForward > 0.25f )
    {
        float xScale = localOffset.x / equatorForward;
        float longitudeDelta = xScale * AG_AtanRatio( curvature * xScale );
        float longitudeAngle = curvature * longitudeDelta;
        float halfAngle = sin( longitudeAngle * 0.5f );
        float loss = 2.0f * halfAngle * halfAngle;
        float latitudeCosine = sqrt( max(localNormal.x * localNormal.x +
            equatorForward * equatorForward,0.0f) );
        float halfSinc=AG_Sinc(longitudeAngle*0.5f);
        float lossOverCurvature=0.5f*curvature*longitudeDelta*longitudeDelta*halfSinc*halfSinc;
        float zSineScale = localOffset.z - s0*latitudeCosine*lossOverCurvature;
        float zCosine = localNormal.y + c0 * latitudeCosine * loss;
        if ( zCosine > 0.25f )
        {
            float zScale = zSineScale / zCosine;
            float deltaLatitudeScale = zScale * AG_AtanRatio( curvature * zScale );
            flat.x = frac( (focus.x + longitudeDelta*AG_LongitudeDenominator()) / MAP_SIZE_X ) * MAP_SIZE_X;
            flat.z = AG_Northing(AG_Metric(focus.z,a) + deltaLatitudeScale/AG_BaseRadius(),a);
            return true;
        }
    }
    float longitude = AG_Atan2Stable( localNormal.x, equatorForward );
    float latitudeCosine = sqrt( max( localNormal.x * localNormal.x +
        equatorForward * equatorForward, 0.0f ) );
    float halfLongitude = longitude * 0.5f * AG_Sinc( longitude * 0.5f );
    float longitudeLoss = 2.0f * halfLongitude * halfLongitude;
    // Exact relative-latitude identity, without subtracting two close angles.
    float deltaSine = localNormal.z - s0 * latitudeCosine * longitudeLoss;
    float deltaCosine = localNormal.y + c0 * latitudeCosine * longitudeLoss;
    float deltaLatitude = AG_Atan2Stable( deltaSine, deltaCosine );
    float x = focus.x + longitude / curvature * AG_LongitudeDenominator();
    flat.x = frac( x / MAP_SIZE_X ) * MAP_SIZE_X;
    flat.z=AG_Northing(AG_Metric(focus.z,a) + deltaLatitude/a,a);
    return true;
}

#ifdef PIXEL_SHADER
// One screen pixel of analytic coverage, independent of mesh MSAA.
float AG_EarthPixelCoverage(float3 carrier)
{
    float a=AG_Amount();
    if(a<=0.0f) return 1.0f;
    float k=a/AG_BaseRadius();
    float3 q=AG_TangentNormal()+k*(vCamPos-AG_Focus());
    float3 ray=normalize(carrier-vCamPos);
    float along=max(0.0f,-dot(q,ray));
    float distance=length(q+along*ray);
    float width=max(fwidth(distance),0.0000001f);
    return saturate(0.5f+(1.0f-distance)/width);
}
#endif

// Preserve engine-friendly depth ordering: project the curved point along its
// camera ray onto the original overlay height, retaining its screen position.
float3 AG_Project( float3 flat )
{
    if ( AG_MaterialAmount() <= 0.0f )
        return flat;
    float3 surface = AG_Surface( flat );
    float denominator = surface.y - vCamPos.y;
    if ( abs( denominator ) < 0.000001f )
        return flat;
    float scale = ( flat.y - vCamPos.y ) / denominator;
    float3 projected = vCamPos + ( surface - vCamPos ) * scale;
    projected.y = flat.y;
    return projected;
}

float AG_Visibility( float3 flat )
{
    if ( AG_Amount() <= 0.0f )
        return 1.0f;
    return dot( AG_SurfaceNormal( flat ), normalize( vCamPos - AG_Surface( flat ) ) );
}

float3 AG_SafeNormalize(float3 value)
{
    return value*rsqrt(max(dot(value,value),0.00000001f));
}

// Shared engine clock (standardfuncsgfx.fxh, CBuffer 0 / c22.y). This clock
// continues while the simulation is paused, so the distant planet can keep
// rotating through its day/night cycle without depending on camera input.
float AG_AnimationTime()
{
    return vFoWOpacity_Time.y;
}

// Turn an Earth-fixed geographic direction into the current globe's tangent
// frame. Longitude is measured from the absolute map axis, then made relative
// to the geographic focus before applying the same partial-curvature rotation
// used by AG_Angles. This keeps the sun attached to the map as the camera pans.
float3 AG_GeographicAxisDirection( float longitude, float latitude )
{
    float lon = longitude - frac( AG_Focus().x / MAP_SIZE_X ) * ( 2.0f * AG_PI );
    float2 longitudeSC = float2( cos( lon ), sin( lon ) );
    float2 focusLatitudeSC = float2( cos( AG_ViewLatitude() ), sin( AG_ViewLatitude() ) );
    float cl = cos(latitude);
    float sl = sin(latitude);
    float3 localDirection = float3(
        cl * longitudeSC.y,
        cl * longitudeSC.x * focusLatitudeSC.x + sl * focusLatitudeSC.y,
        sl * focusLatitudeSC.x - cl * focusLatitudeSC.y * longitudeSC.x );
    // AG_FromTangent is an orthonormal frame transform, so the unit local
    // direction remains unit and needs no second normalization here.
    return AG_FromTangent( localDirection );
}

// Keep both illuminants unit length. Crossfade their BRDF responses below,
// never their directions: opposite directions have no stable normalized lerp.
float3 AG_CameraSunDirection()
{
    return normalize(-0.48f*vCamRightDir+0.38f*vCamUpDir-0.78f*vCamLookAtDir);
}

float AG_DayNightBlend()
{
#if AG_ENABLE_DAY_NIGHT
    return smoothstep(0.16f,0.82f,AG_Amount());
#else
    return 0.0f;
#endif
}

float3 AG_SunDirection()
{
#if AG_ENABLE_DAY_NIGHT
    float phase=frac(AG_AnimationTime()/1200.0f)*(2.0f*AG_PI)+AG_PI;
    return AG_GeographicAxisDirection(phase,-18.0f*AG_DEGREES);
#else
    return AG_CameraSunDirection();
#endif
}

float AG_Daylight(float3 normal,float3 sun)
{
#if AG_ENABLE_DAY_NIGHT
    float moving=smoothstep(-0.085f,0.19f,dot(normal,sun));
    float fixed=smoothstep(-0.085f,0.19f,dot(normal,AG_CameraSunDirection()));
    return lerp(fixed,moving,AG_DayNightBlend());
#else
    return 1.0f;
#endif
}

float AG_HaloDaylight(float3 normal,float3 sun)
{
    return 0.30f+0.70f*saturate(dot(normal,sun)+0.2f);
}

float AG_SolarGlint(float3 normal,float3 view,float3 sun)
{
    float3 halfway=AG_SafeNormalize(view+sun);
    float facing=saturate(dot(normal,halfway));
    float glint=pow(facing,180.0f)*0.30f+pow(facing,28.0f)*0.035f;
    return glint*smoothstep(0.0f,0.2f,dot(normal,sun));
}

float AG_OceanGlint(float3 normal,float3 view,float3 sun)
{
    float moving=AG_SolarGlint(normal,view,sun);
    float blend=AG_DayNightBlend();
    if (blend<=0.0f || blend>=1.0f) return moving;
    return lerp(AG_SolarGlint(normal,view,AG_CameraSunDirection()),moving,blend);
}

#endif
]]
