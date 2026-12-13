Code
[[
#ifndef AETHER_MOON_SCENE
#define AETHER_MOON_SCENE

// Textured lunar disc for a full-screen sky ray.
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

    // Tidal-lock the lunar surface toward Earth as the moon revolves.
    moonForward = -radial;
    moonEast = normalize( cross( orbitNormal, moonForward ) );
    // Both orbit bases run south at U x V. Keep lunar north up.
    moonNorth = -orbitNormal;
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

// Physical atlas padding, outside the wrapped geographic chart.
float2 CMG_BodyUV(float3 n)
{
    n /= max(dot(abs(n),float3(1,1,1)),0.00001f);
    if (n.z<0.0f)
        n.xy=(1.0f-abs(n.yx))*(step(float2(0,0),n.xy)*2.0f-1.0f);
    return (float2(864,128)+n.xy*float2(96,-96))/float2(1024,512);
}

// Use the ray footprint rather than discontinuous derivatives across folds.
float4 CMG_BodySample(in sampler2D atlas,float3 n,float pixelSpan,float facing)
{
    float footprint=40.0f*pixelSpan/max(0.4f,facing);
    float lod=3.0f+min(2.0f,log2(max(1.0f,footprint)));
    return tex2Dlod(atlas,float4(CMG_BodyUV(n),0.0f,lod));
}

// A one-pixel transition remains smooth when the Sun is only 12 pixels wide.
float CMG_SunCoverage(float q,float pixelSpan)
{
    float edge=max(0.001f,0.60f*pixelSpan);
    return 1.0f-smoothstep(1.0f-edge,1.0f+edge,q);
}

float3 CMG_Photosphere(in sampler2D atlas,float3 n,float pixelSpan,float facing)
{
    // Limit contrast in unresolved spots. Match the day-side land/sea sample.
    float heat=lerp(0.52f,CMG_BodySample(atlas,n,pixelSpan,facing).g,0.55f);
    float3 gold=lerp(float3(1.0f,0.46f,0.10f),float3(1.0f,0.97f,0.72f),heat);
    float umbra=0.55f+0.45f*smoothstep(0.0f,0.24f,heat);
    return gold*(0.74f*umbra)*lerp(float3(0.95f,0.67f,0.45f),float3(1,1,1),sqrt(facing));
}

float4 AG_MoonRay(in sampler2D atlas,
    float3 rayOrigin,
    float3 rayDirection,
    float3 earthCenter,
    float earthRadius,
    float3 orbitBasisU,
    float3 orbitBasisV,
    float3 sunOffset,
    float eastSign,
    float sceneTimeSeconds,
    float orbitPeriodSeconds,
    out float hitDistance )
{
    hitDistance = -1.0f;
    float angularFootprint=0.0f,originFootprint=0.0f;
#ifdef PIXEL_SHADER
    // Evaluate ray derivatives before the varying per-pixel disc rejection.
    originFootprint=max(length(ddx(rayOrigin)),length(ddy(rayOrigin)));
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
        // The menu uses XY on screen, the map uses XZ.
        eastSign * dot( surfaceNormal, moonEast ),
        dot( surfaceNormal, moonNorth ),
        dot( surfaceNormal, moonForward ) );

    float facing=saturate(dot(surfaceNormal,-rayDirection));
    float pixelSpan=(originFootprint+angularFootprint*abs(hitDistance))/moonRadius;
    float rock=CMG_BodySample(atlas,localNormal,pixelSpan,facing).a;
    // Use the actual luminous centre. All positions below are Earth-relative.
    float3 pointFromEarth=moonCenter-earthCenter+surfaceNormal*moonRadius;
    float3 lightDir=normalize(sunOffset-pointFromEarth);
    float diffuse=saturate(dot(surfaceNormal,lightDir));
    // Closest approach of the light ray to Earth. A soft penumbra and
    // copper-coloured residual light keep the eclipsed disc visible.
    float3 closest=pointFromEarth-lightDir*min(0.0f,dot(pointFromEarth,lightDir));
    float clearance=dot(closest,closest)/(earthRadius*earthRadius);
    float sunlight=smoothstep(0.74f,1.30f,clearance);
    float3 earthshine=float3(0.15f,0.18f,0.23f);
    float3 lit=lerp(float3(0.48f,0.28f,0.22f),float3(1.0f,0.98f,0.93f),sunlight);
    float3 light=lerp(earthshine,lit,sqrt(diffuse));
    float3 color=(0.30f+0.76f*rock)*light*(0.86f+0.14f*facing);
    return float4( color, coverage );
}

#endif
]]
