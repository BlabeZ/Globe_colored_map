
Code
[[
#ifndef AETHER_AURORA_SCENE
#define AETHER_AURORA_SCENE

#ifndef AG_ENABLE_AURORA
#define AG_ENABLE_AURORA 1
#endif

#ifndef AG_AURORA_LAYERS
#define AG_AURORA_LAYERS 3
#endif
#ifndef AG_VISUAL020_FAST_PATHS
#define AG_VISUAL020_FAST_PATHS 0
#endif

// Aurora is an atmospheric feature and enters before the distant orbit.
// Keep the Sun/Moon camera safety gate independent.
float AG_AuroraSceneFade()
{
#if AG_ENABLE_AURORA
    float a=AG_Amount();
    if (a<=0.66f) return 0.0f;
    float ratio=length(vCamPos-AG_Center())/AG_Radius();
    return smoothstep(0.66f,0.86f,a)*smoothstep(1.40f,1.70f,ratio);
#else
    return 0.0f;
#endif
}

// Positive ray/sphere intersection. The ray is normalized; the nearer root is
// returned when outside, and the positive exit root when starting inside.
bool AG_AuroraRaySphereRoots(float3 rayOrigin, float3 rayDirection,
    float3 sphereCenter, float sphereRadius,
    out float nearDistance, out float farDistance)
{
    float3 offset = rayOrigin - sphereCenter;
    float b = dot(offset, rayDirection);
    float c = dot(offset, offset) - sphereRadius * sphereRadius;
    float discriminant = b * b - c;
    if (discriminant < 0.0f)
    {
        nearDistance = -1.0f;
        farDistance = -1.0f;
        return false;
    }

    float root = sqrt(max(discriminant, 0.0f));
    nearDistance = -b - root;
    farDistance = -b + root;
    return farDistance > 0.0001f;
}

// One analytic, sampler-free sample of the magnetic curtain volume. The
// shell point is derived from geography, so zoom cannot move the ribbons.
float3 AG_AuroraSegment(float3 earthCenter, float earthRadius,
    float3 magneticAxis, float3 magneticEast, float3 magneticRef,
    float3 towardSun, float sceneTime, float3 shellPoint,
    float arcPhase, float strength);

float3 AG_AuroraLayer(float3 rayOrigin, float3 rayDirection,
    float3 earthCenter, float earthRadius, float earthLimit,
    float moonDistance, float moonOpacity,
    float3 magneticAxis, float3 magneticEast, float3 magneticRef,
    float3 towardSun, float sceneTime, float shellRatio,
    float arcPhase, float strength)
{
    float shellNear, shellFar;
    if (!AG_AuroraRaySphereRoots(rayOrigin, rayDirection, earthCenter,
            earthRadius * shellRatio, shellNear, shellFar))
        return 0.0f;

    // The nearest positive shell crossing is the visible curtain. It is
    // clipped by the nearest actual map hit and the solid Earth sphere.
    float shellDistance = shellNear > 0.0001f ? shellNear : shellFar;
    if (shellDistance >= earthLimit - 0.0005f)
        return 0.0f;
    float3 shellPoint = rayOrigin + rayDirection * shellDistance;
    float moonVisibility = shellDistance < moonDistance ? 1.0f : 1.0f - moonOpacity;
    return moonVisibility * AG_AuroraSegment(earthCenter, earthRadius, magneticAxis,
        magneticEast, magneticRef, towardSun, sceneTime, shellPoint,
        arcPhase, strength);
}

float3 AG_AuroraSegment(float3 earthCenter, float earthRadius, float3 magneticAxis,
    float3 magneticEast, float3 magneticRef, float3 towardSun,
    float sceneTime, float3 shellPoint, float arcPhase, float strength)
{
    float3 radial = AG_SafeNormalize(shellPoint - earthCenter);
    float magneticLatitude = abs(dot(radial, magneticAxis));
    float sunFacing = dot(radial, towardSun);

    // The folded curtain spans roughly 63..80 magnetic degrees. Reject remote
    // latitudes and deep daylight before evaluating longitude harmonics.
    if (magneticLatitude < 0.89f || magneticLatitude > 0.985f ||
        sunFacing >= 0.22f)
        return 0.0f;

    // Magnetic longitude is periodic. Every use below is a sine/cosine of an
    // integer multiple, so the atan2 branch cut cannot become a visible seam.
    float longitudeEast = dot(radial, magneticEast);
    float longitudeNorth = dot(radial, magneticRef);
    float magneticLongitude = atan2(longitudeEast, longitudeNorth);

    // Three independent animation periods keep the fold, arc drift, and
    // brightness breathing from visibly repeating together.
    float phase600 = sceneTime * (6.28318530718f / 600.0f);
    float phase900 = sceneTime * (6.28318530718f / 900.0f);
    float phase7200 = sceneTime * (6.28318530718f / 7200.0f);
    float wave3 = sin(3.0f * magneticLongitude + phase7200 + arcPhase);
    float wave5 = sin(5.0f * magneticLongitude - phase600 + arcPhase);

    // A broad, gently broken oval is the luminous curtain body. Longitude
    // harmonics bend the arc by less than two degrees instead of drawing
    // unrelated cross-world stripes.
    float centerSin = 0.939693f + 0.342020f *
        (0.014f * wave3 + 0.004f * wave5);
    float curtainHeight = (magneticLatitude - centerSin) / 0.0115f;
    float oval = exp2(-0.68f * curtainHeight * curtainHeight);
    oval *= 1.0f - smoothstep(2.8f, 5.0f, abs(curtainHeight));
    float polarExtent = smoothstep(0.89f, 0.915f, magneticLatitude) *
        (1.0f - smoothstep(0.978f, 0.989f, magneticLatitude));

    // Three drifting, unequal longitude windows make separate auroral arcs
    // instead of a complete ring. Their smoothly wrapped angular distances
    // remain continuous at atan2's branch cut.
    const float tau = 6.28318530718f;
    float centerA = -2.18f + 0.10f * sin(phase7200 + 0.4f * wave3);
    float centerB = -0.10f + 0.09f * sin(phase900 + 0.7f * wave5);
    float centerC = 2.12f + 0.12f * sin(phase600 + 0.5f * wave3);
    float distanceA = abs(magneticLongitude - centerA);
    float distanceB = abs(magneticLongitude - centerB);
    float distanceC = abs(magneticLongitude - centerC);
    distanceA = min(distanceA, tau - distanceA);
    distanceB = min(distanceB, tau - distanceB);
    distanceC = min(distanceC, tau - distanceC);
    float arcA = 1.0f - smoothstep(0.43f, 0.72f, distanceA);
    float arcB = 1.0f - smoothstep(0.36f, 0.65f, distanceB);
    float arcC = 1.0f - smoothstep(0.48f, 0.78f, distanceC);
    float arcMask = saturate(max(arcA, max(arcB * 0.92f, arcC * 0.86f)));

    // A few tapered folds ripple inside each broad arc. The low angular
    // frequencies avoid a uniform radial brush when viewed over the pole.
    float fold = saturate(0.5f + 0.5f *
        sin(7.0f * magneticLongitude + phase900 +
            1.5f * curtainHeight + 0.30f * wave3));
    float fineFold = saturate(0.5f + 0.5f *
        sin(13.0f * magneticLongitude - phase600 +
            0.9f * curtainHeight + 0.25f * wave5));
    float ribbons = 0.20f + 0.64f * pow(fold, 3.0f) +
        0.16f * pow(fineFold, 5.0f);
    float broadPatch = 0.78f + 0.22f * (0.5f + 0.5f * wave3);
    float breathing = 0.88f + 0.12f *
        (0.5f + 0.5f * sin(phase900 + arcPhase));
    float night = 1.0f - smoothstep(-0.14f, 0.12f, sunFacing);
    float intensity = oval * polarExtent * arcMask * ribbons * broadPatch *
        breathing * night * strength;

    // Altitude-stratified colour: saturated green below, emerald/cyan in the
    // folds, then a restrained violet tint only at the very top of the shell.
    float height = saturate((length(shellPoint - earthCenter) /
        earthRadius - 1.006f) / 0.016f);
    float3 auroraColor = lerp(float3(0.025f, 0.78f, 0.18f),
        float3(0.025f, 0.92f, 0.62f), smoothstep(0.10f, 0.62f, height));
    auroraColor = lerp(auroraColor, float3(0.16f, 0.55f, 0.92f),
        smoothstep(0.55f, 1.0f, height) * 0.62f);
    auroraColor = lerp(auroraColor, float3(0.48f, 0.20f, 0.86f),
        smoothstep(0.86f, 1.0f, height) * 0.20f);
    return auroraColor * intensity;
}

// Evaluate each shell once. The caller has already blended the Moon; a shell
// behind the lunar surface is attenuated by its fractional coverage, while a
// shell in front remains visible. This also handles the antialiased Moon limb.
float3 AG_AuroraEmission(float3 rayDirection, float3 center, float radius,
    float3 sun, float sceneTime, float earthDistance,
    float moonDistance, float moonOpacity)
{
#if AG_ENABLE_AURORA
    float outerNear, outerFar;
    if (!AG_AuroraRaySphereRoots(vCamPos, rayDirection, center,
            radius *
#if AG_AURORA_LAYERS >= 2
            1.022f,
#else
            1.016f,
#endif
            outerNear, outerFar))
        return 0.0f;

    float earthLimit = 1.0e20f;
    if (earthDistance > 0.0f && earthDistance < 1.0e14f)
        earthLimit = min(earthLimit, earthDistance);
#if !AG_VISUAL020_FAST_PATHS
    float earthNear, earthFar;
    if (AG_AuroraRaySphereRoots(vCamPos, rayDirection, center, radius,
            earthNear, earthFar))
    {
        float solidEarthDistance = earthNear > 0.0001f ? earthNear : earthFar;
        earthLimit = min(earthLimit, solidEarthDistance);
    }
#endif

    float3 magneticAxis = AG_GeographicAxisDirection(
        -72.0f * AG_DEGREES, 79.0f * AG_DEGREES);
    // Longitude +18 is exactly 90 degrees east of the magnetic-pole meridian.
    float3 magneticEast = AG_GeographicAxisDirection(
        18.0f * AG_DEGREES, 0.0f);
    float3 magneticRef = AG_SafeNormalize(cross(magneticAxis, magneticEast));
    float3 emission = 0.0f;
#if AG_AURORA_LAYERS >= 3
    emission += AG_AuroraLayer(vCamPos, rayDirection, center, radius,
        earthLimit, moonDistance, moonOpacity, magneticAxis, magneticEast,
        magneticRef, sun, sceneTime, 1.006f, 0.0f, 0.18f);
    emission += AG_AuroraLayer(vCamPos, rayDirection, center, radius,
        earthLimit, moonDistance, moonOpacity, magneticAxis, magneticEast,
        magneticRef, sun, sceneTime, 1.013f, 0.0f, 0.36f);
#elif AG_AURORA_LAYERS >= 2
    emission += AG_AuroraLayer(vCamPos, rayDirection, center, radius,
        earthLimit, moonDistance, moonOpacity, magneticAxis, magneticEast,
        magneticRef, sun, sceneTime, 1.013f, 0.0f, 0.40f);
#endif
    // Reuse the outer roots rather than solving this same sphere a second time.
    float outerDistance = outerNear > 0.0001f ? outerNear : outerFar;
    if (outerDistance < earthLimit - 0.0005f)
    {
        float moonVisibility = outerDistance < moonDistance ? 1.0f : 1.0f - moonOpacity;
        emission += moonVisibility * AG_AuroraSegment(center, radius,
            magneticAxis, magneticEast, magneticRef, sun, sceneTime,
            vCamPos + rayDirection * outerDistance,
#if AG_AURORA_LAYERS >= 2
            0.0f, 0.42f);
#else
            0.0f, 0.42f);
#endif
    }
    return emission;
#else
    return 0.0f;
#endif
}

// Standalone compatibility entry for diagnostics and older compositors.
// The 0.2.0 scene uses AG_AuroraEmission directly and never calls this twice.
float3 AG_CompositeAurora(float3 color, float3 carrier, float earthDistance)
{
    float fade = AG_AuroraSceneFade();
    if (fade <= 0.0f) return color;
    return color + fade * AG_AuroraEmission(AG_SafeNormalize(carrier - vCamPos),
        AG_Center(), AG_Radius(), AG_SunDirection(), AG_AnimationTime(),
        earthDistance, -1.0f, 0.0f);
}

#endif // AETHER_AURORA_SCENE
]]
