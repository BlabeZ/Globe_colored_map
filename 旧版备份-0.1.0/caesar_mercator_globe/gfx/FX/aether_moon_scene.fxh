Code
[[
#ifndef AETHER_MOON_SCENE
#define AETHER_MOON_SCENE

// Procedural, sampler-free lunar disc for a full-screen sky ray.
// The caller owns visibility gating, Earth compositing, and the time source.
static const float AG_MOON_TAU = 6.28318530717958647692f;

// Shared compressed lunar orbit. Every pass that tests the moon (sky,
// rendered Earth surface, labels, or borders) must use this exact geometry.
// The basis vectors are returned in the moon's tidally locked local frame.
void AG_MoonGeometry(
    float3 earthCenter,
    float earthRadius,
    float3 orbitBasisU,
    float3 orbitBasisV,
    float sceneTimeSeconds,
    float orbitPeriodSeconds,
    out float3 moonCenter,
    out float moonRadius,
    out float3 moonEast,
    out float3 moonNorth,
    out float3 moonForward )
{
    float safeEarthRadius = max( earthRadius, 0.001f );
    float phase = AG_MOON_TAU * frac( sceneTimeSeconds / max( orbitPeriodSeconds, 0.001f ) );
    float3 orbitU = normalize( orbitBasisU );
    float3 orbitV = normalize( orbitBasisV - orbitU * dot( orbitBasisV, orbitU ) );
    float3 orbitNormal = normalize( cross( orbitU, orbitV ) );
    float3 radial = orbitU * cos( phase ) + orbitV * sin( phase );

    moonCenter = earthCenter + radial * ( safeEarthRadius * 1.75f );
    moonRadius = safeEarthRadius * 0.085f;

    // Tidal-lock the procedural markings toward Earth as the moon revolves.
    moonForward = -radial;
    moonEast = normalize( cross( orbitNormal, moonForward ) );
    moonNorth = cross( moonForward, moonEast );
}

// Exact positive intersection distance for a ray and a sphere. The ray
// direction must be normalized. Returns false when the sphere is behind the
// ray or missed; origins inside the sphere use the positive exit distance.
bool AG_MoonRaySphereHit(
    float3 rayOrigin,
    float3 rayDirection,
    float3 sphereCenter,
    float sphereRadius,
    out float hitDistance )
{
    float3 offset = rayOrigin - sphereCenter;
    float b = dot( offset, rayDirection );
    float c = dot( offset, offset ) - sphereRadius * sphereRadius;
    float discriminant = b * b - c;
    if ( discriminant < 0.0f )
    {
        hitDistance = -1.0f;
        return false;
    }

    float root = sqrt( max( discriminant, 0.0f ) );
    float nearDistance = -b - root;
    float farDistance = -b + root;
    hitDistance = nearDistance > 0.0001f ? nearDistance : farDistance;
    return hitDistance > 0.0001f;
}

// A soft, bowl-shaped crater and raised rim. Directions are unit vectors;
// radius is the crater's angular radius in radians.
float AG_MoonCrater(
    float3 surfaceDirection,
    float3 craterDirection,
    float angularRadius,
    out float rim )
{
    float craterDistance = 1.0f - dot( surfaceDirection, craterDirection );
    // Small-angle 1-cos(r) approximation (largest crater error < 0.5%),
    // avoiding six additional transcendental instructions in ps_3_0.
    float radius = 0.5f * angularRadius * angularRadius;
    float bowl = 1.0f - smoothstep( radius * 0.42f, radius, craterDistance );
    rim = smoothstep( radius * 0.82f, radius * 0.96f, craterDistance ) *
          ( 1.0f - smoothstep( radius * 1.04f, radius * 1.28f, craterDistance ) );
    return bowl;
}

// Crater walls tilt the lighting normal towards the crater center; rims
// tilt it back out. Coverage and the actual sphere/depth never change.
float3 AG_MoonReliefSlope(float3 n,float3 crater,float radius,
    float bowl,float rim,float footprint)
{
    float wall=4.0f*bowl*(1.0f-bowl);
    float resolved=1.0f-smoothstep(0.25f,0.90f,footprint/max(radius,0.03f));
    float3 tangent=crater-n*dot(n,crater);
    return tangent*((0.24f*wall-0.075f*rim)/max(radius,0.03f))*resolved;
}

// Small impact basins in a 3-D lunar grid, with zero coverage before cell
// edges. A spherical direction anchors them without polar or longitude seams.
// Unresolved pits fade out instead of sparkling on a small lunar disc.
float4 AG_MoonFineImpacts(float3 n,float footprint,float frequency)
{
    float3 grid=n*frequency;
    float3 cell=frac(grid)-0.5f;
    float3 p=frac(floor(grid)*float3(0.1031f,0.1030f,0.0973f));
    p+=dot(p,p.yxz+33.33f);
    float h=frac((p.x+p.y)*p.z);
    float r=0.22f+0.08f*h;
    float d=length(cell);
    float bowl=1.0f-smoothstep(r*0.38f,r*0.82f,d);
    float rim=smoothstep(r*0.80f,r*0.95f,d)*(1.0f-smoothstep(r*1.04f,r*1.25f,d));
    float resolved=1.0f-smoothstep(0.10f,0.40f,footprint*frequency);
    float coverage=smoothstep(0.38f,0.52f,h)*resolved;
    float wall=4.0f*bowl*(1.0f-bowl);
    float3 tangent=cell-n*dot(cell,n);
    float3 slope=-tangent*((0.16f*wall-0.045f*rim)/r);
    return float4(slope,-0.075f*bowl+0.035f*rim)*coverage;
}

// Returns lunar RGB and edge coverage in alpha; alpha is zero for a miss.
// hitDistance is the nearest visible ray distance, or -1 for a miss. The
// small discriminant band gives a fixed subpixel-like limb transition without
// derivatives, texture samplers, or screen-space state.
float4 AG_MoonRay(
    float3 rayOrigin,
    float3 rayDirection,
    float3 earthCenter,
    float earthRadius,
    float3 orbitBasisU,
    float3 orbitBasisV,
    float3 towardSun,
    float sceneTimeSeconds,
    float orbitPeriodSeconds,
    out float hitDistance )
{
    hitDistance = -1.0f;
    float angularFootprint=0.0f;
#ifdef PIXEL_SHADER
    // Evaluate ray derivatives before the varying per-pixel disc rejection.
    angularFootprint=max(length(ddx(rayDirection)),length(ddy(rayDirection)));
#endif

    float3 moonCenter;
    float moonRadius;
    float3 moonEast, moonNorth, moonForward;
    AG_MoonGeometry(
        earthCenter, earthRadius, orbitBasisU, orbitBasisV,
        sceneTimeSeconds, orbitPeriodSeconds,
        moonCenter, moonRadius, moonEast, moonNorth, moonForward );

    float3 offset = rayOrigin - moonCenter;
    float b = dot( offset, rayDirection );
    float3 closestOffset = offset - rayDirection * b;
    float radiusSquared = moonRadius * moonRadius;
    float discriminant = radiusSquared - dot( closestOffset, closestOffset );
    float normalizedEdge = discriminant / max( radiusSquared, 0.000001f );
    float coverage = smoothstep( -0.015f, 0.006f, normalizedEdge );
    if ( coverage <= 0.0f )
        return float4( 0.0f, 0.0f, 0.0f, 0.0f );

    float root = sqrt( max( discriminant, 0.0f ) );
    float nearDistance = -b - root;
    float farDistance = -b + root;
    float candidateDistance = nearDistance > 0.0001f ? nearDistance : farDistance;
    if ( candidateDistance <= 0.0001f )
        return float4( 0.0f, 0.0f, 0.0f, 0.0f );

    // At the antialias fringe outside the mathematical silhouette, shade the
    // nearest tangent point while keeping the partial coverage from above.
    hitDistance = discriminant < 0.0f ? -b : candidateDistance;
    float3 surfaceNormal = normalize( rayOrigin + rayDirection * hitDistance - moonCenter );
    float3 localNormal = float3(
        dot( surfaceNormal, moonEast ),
        dot( surfaceNormal, moonNorth ),
        dot( surfaceNormal, moonForward ) );

    // Broad, subdued lunar maria.
    float mariaA = smoothstep( 0.79f, 0.94f, dot( localNormal, float3( 0.273f, 0.683f, 0.677f ) ) );
    float mariaB = smoothstep( 0.83f, 0.96f, dot( localNormal, float3( -0.746f, 0.326f, 0.581f ) ) );
    float mariaC = smoothstep( 0.86f, 0.975f, dot( localNormal, float3( 0.108f, -0.942f, 0.318f ) ) );

    // Six hand-placed procedural craters at progressively smaller scales.
    // Their fixed local directions are original shader data, not an asset.
    float rim0, rim1, rim2, rim3, rim4, rim5;
    float bowl0 = AG_MoonCrater( localNormal, float3( 0.267261f, 0.534522f, 0.801784f ), 0.235f, rim0 );
    float bowl1 = AG_MoonCrater( localNormal, float3( -0.872872f, 0.436436f, 0.218218f ), 0.155f, rim1 );
    float bowl2 = AG_MoonCrater( localNormal, float3( 0.872872f, -0.218218f, 0.436436f ), 0.112f, rim2 );
    float bowl3 = AG_MoonCrater( localNormal, float3( -0.408248f, -0.816497f, 0.408248f ), 0.082f, rim3 );
    float bowl4 = AG_MoonCrater( localNormal, float3( 0.577350f, 0.577350f, -0.577350f ), 0.061f, rim4 );
    float bowl5 = AG_MoonCrater( localNormal, float3( -0.267261f, 0.801784f, -0.534522f ), 0.047f, rim5 );
    float bowls = saturate( bowl0 * 0.18f + bowl1 * 0.15f + bowl2 * 0.13f +
                            bowl3 * 0.11f + bowl4 * 0.09f + bowl5 * 0.07f );
    float rims = saturate( rim0 * 0.55f + rim1 * 0.48f + rim2 * 0.42f +
                           rim3 * 0.36f + rim4 * 0.30f + rim5 * 0.24f );

    float footprint=angularFootprint*abs(hitDistance)/max(moonRadius,0.001f)
        /max(0.22f,dot(surfaceNormal,-rayDirection));
    float3 slope=AG_MoonReliefSlope(localNormal,float3(0.267261f,0.534522f,0.801784f),0.235f,bowl0,rim0,footprint);
    slope+=AG_MoonReliefSlope(localNormal,float3(-0.872872f,0.436436f,0.218218f),0.155f,bowl1,rim1,footprint);
    slope+=AG_MoonReliefSlope(localNormal,float3(0.872872f,-0.218218f,0.436436f),0.112f,bowl2,rim2,footprint);
    slope+=AG_MoonReliefSlope(localNormal,float3(-0.408248f,-0.816497f,0.408248f),0.082f,bowl3,rim3,footprint);
    slope+=AG_MoonReliefSlope(localNormal,float3(0.577350f,0.577350f,-0.577350f),0.061f,bowl4,rim4,footprint);
    slope+=AG_MoonReliefSlope(localNormal,float3(-0.267261f,0.801784f,-0.534522f),0.047f,bowl5,rim5,footprint);
    float4 impacts=AG_MoonFineImpacts(localNormal,footprint,9.3f)*0.65f
        +AG_MoonFineImpacts(localNormal,footprint,17.1f)*0.35f;
    slope+=impacts.xyz;
    float3 reliefNormal=normalize(localNormal+slope);
    float3 albedo = float3(0.575f,0.568f,0.548f);
    albedo-=mariaA*float3(0.125f,0.123f,0.116f);
    albedo-=mariaB*float3(0.090f,0.087f,0.082f);
    albedo-=mariaC*float3(0.060f,0.058f,0.052f);
    float detailFade=1.0f-smoothstep(0.025f,0.10f,footprint);
    float geology=sin(dot(localNormal,float3(11.0f,7.0f,15.0f)))
        *sin(dot(localNormal,float3(-17.0f,13.0f,5.0f)));
    albedo*=1.0f-bowls*0.85f+geology*0.025f*detailFade+impacts.w;
    albedo+=rims*float3(0.046f,0.044f,0.040f);
    float3 lightDirection=normalize(towardSun);
    float3 localLight=float3(dot(lightDirection,moonEast),
        dot(lightDirection,moonNorth),dot(lightDirection,moonForward));
    float diffuse=saturate(dot(reliefNormal,localLight));
    float illumination=0.065f+0.935f*diffuse;
    float limb=0.92f+0.08f*saturate(dot(surfaceNormal,-rayDirection));
    float3 color = albedo * illumination * limb;
    return float4( color, coverage );
}

#endif
]]
