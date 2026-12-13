Code
[[
#ifndef AETHER_SUN_SCENE
#define AETHER_SUN_SCENE

// A compact, deliberately artistic finite-distance Sun. The surface lighting
// keeps using the same geographic direction; only the visible disc is drawn
// at a compressed distance so it remains present in ordinary globe views.
float3 CMG_SunOffset(float earthRadius,float3 direction)
{
    return direction*(earthRadius*7.5f);
}

void AG_SunGeometry(float3 earthCenter,float earthRadius,float3 towardSun,
    out float3 sunCenter,out float sunRadius)
{
    float3 direction=AG_SafeNormalize(towardSun);
    // Keep the visible solar body on the same radial vector used by the
    // surface-light model, but put it far enough out to read as a star.
    // The compressed artistic scale remains deliberately non-astronomical.
    sunCenter=earthCenter+CMG_SunOffset(earthRadius,direction);
    // A sphere of radius distance * sin(angular radius) spans 1919 arcsec.
    float cameraDistance=length(sunCenter-vCamPos);
    sunRadius=cameraDistance*0.0046517705f;
}

// Exact positive ray/sphere distance. The ray direction must be normalized.
bool AG_SunRaySphereHit(float3 rayOrigin,float3 rayDirection,
    float3 sphereCenter,float sphereRadius,out float hitDistance,
    out float3 hitNormal)
{
    float3 offset=rayOrigin-sphereCenter;
    float b=dot(offset,rayDirection);
    // Avoid subtracting two nearly equal squared distances at the limb.
    float3 closest=offset-rayDirection*b;
    float discriminant=sphereRadius*sphereRadius-dot(closest,closest);
    if (discriminant<0.0f)
    {
        hitDistance=-1.0f;
        hitNormal=float3(0.0f,0.0f,0.0f);
        return false;
    }
    float root=sqrt(max(discriminant,0.0f));
    float nearDistance=-b-root;
    float farDistance=-b+root;
    hitDistance=nearDistance>0.0001f ? nearDistance : farDistance;
    if (hitDistance<=0.0001f)
    {
        hitDistance=-1.0f;
        hitNormal=float3(0.0f,0.0f,0.0f);
        return false;
    }
    hitNormal=AG_SafeNormalize(rayOrigin+rayDirection*hitDistance-sphereCenter);
    return true;
}

// Returns the finite solar disc and a restrained warm-white corona. The
// caller compares hitDistance with Earth and Moon distances before compositing
// so both objects correctly occult the Sun. Halo-only rays use the projected
// center distance for the same ordering test.
float4 AG_SunRay(in sampler2D atlas,float3 rayOrigin,float3 rayDirection,float3 earthCenter,
    float earthRadius,float3 towardSun,out float hitDistance)
{
    hitDistance=-1.0f;
    float3 sunCenter;
    float sunRadius;
    float3 direction=AG_SafeNormalize(towardSun);
    AG_SunGeometry(earthCenter,earthRadius,direction,sunCenter,sunRadius);

    float angularFootprint=0.0f;
#ifdef PIXEL_SHADER
    angularFootprint=max(length(ddx(rayDirection)),length(ddy(rayDirection)));
#endif
    float3 offset=rayOrigin-sunCenter;
    float along=-dot(offset,rayDirection);
    if (along<=0.0001f) return float4(0.0f,0.0f,0.0f,0.0f);
    float3 closest=offset+rayDirection*along;
    float closestSquared=dot(closest,closest);
    float radiusSquared=sunRadius*sunRadius;
    const float haloOuterScale=2.15f;
    float haloOuterSquared=radiusSquared*haloOuterScale*haloOuterScale;
    if (closestSquared>=haloOuterSquared) return float4(0.0f,0.0f,0.0f,0.0f);

    float q=sqrt(closestSquared/radiusSquared);
    float pixelSpan=angularFootprint*along/sunRadius;
    float discCoverage=CMG_SunCoverage(q,pixelSpan);
    float outside=max(q-1.0f,0.0f);
    // Soft compact white inner corona plus a fainter amber outer falloff.
    // Filaments are original low-frequency fields fixed to the solar frame.
    float3 coronaCoord=closest/max(sunRadius,0.001f);
    float filament=0.90f+0.10f*sin(dot(coronaCoord,float3(9.1f,4.7f,6.3f)))
        *sin(dot(coronaCoord,float3(-5.3f,8.1f,3.7f)));
    float haloCoverage=1.0f-smoothstep(1.65f,haloOuterScale,q);
    float haloAlpha=(0.20f*exp2(-outside*8.0f)
        +0.045f*exp2(-outside*3.2f)*filament)*haloCoverage;
    // Reuse the transverse distance for depth and for the tangent fringe.
    float depth=sqrt(max(0.0f,radiusSquared-closestSquared));
    hitDistance=along-depth;
    float3 hitNormal=AG_SafeNormalize(closest-rayDirection*depth);
    float viewFacing=saturate(depth/sunRadius);
    float3 haloColor=lerp(float3(1.0f,0.93f,0.79f),float3(1.0f,0.72f,0.40f),saturate(outside));
    float3 discColor=CMG_Photosphere(atlas,hitNormal,pixelSpan,viewFacing);
    // The caller blends straight alpha. Only the uncovered part shows corona.
    float corona=(1.0f-discCoverage)*haloAlpha*0.55f;
    float alpha=discCoverage+corona;
    float3 color=(discColor*discCoverage+haloColor*corona)/max(0.00001f,alpha);
    return float4(color,alpha);
}

#endif
]]
