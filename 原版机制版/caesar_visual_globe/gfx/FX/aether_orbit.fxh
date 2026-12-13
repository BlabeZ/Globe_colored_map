Code
[[
#ifndef AETHER_ORBITAL_SCENE
#define AETHER_ORBITAL_SCENE

// Only display the compressed orbit once the camera is safely outside it.
// The Moon and Sun are observation-scale features and never obscure close
// map orders.
float AG_OrbitalSceneFade()
{
    float a=AG_Amount();
    if (a<=0.95f) return 0.0f;
    float ratio=length(vCamPos-AG_Center())/AG_Radius();
    return smoothstep(0.95f,1.0f,a)*smoothstep(2.55f,3.15f,ratio);
}

void AG_OrbitalMoonGeometry(out float3 center,out float radius)
{
    float3 east,north,forward;
    AG_MoonGeometry(AG_Center(),AG_Radius(),
        AG_GeographicAxisDirection(0.0f,0.0f),
        AG_GeographicAxisDirection(AG_PI*0.5f,5.0f*AG_DEGREES),
        AG_AnimationTime()+95.0f,600.0f,center,radius,east,north,forward);
}

// Compatibility for older offscreen sky wrappers. The real finite Sun is
// composited once by AG_CompositeOrbitalBodies with Earth/Moon depth ordering.
float3 AG_CompositeSun(float3 color,float3 carrier)
{
    return color;
}

// Earth is the initial color. Composite the nearer finite bodies last, so the
// Sun may pass in front of the visible globe and both the globe and Moon can
// still hide it when their ray hit is closer to the camera.
float3 AG_CompositeOrbitalBodies(in sampler2D atlas,float3 color,float3 ray,float earthDistance,
    float4 moon,float moonDistance)
{
    float fade=AG_OrbitalSceneFade();
    if (fade<=0.0f) return color;

    // The solar photosphere reaches full brightness earlier than the orbital
    // scene fade; a half-transparent grey disc did not read as an emissive star.
    float solarFade=smoothstep(0.0f,0.40f,fade);
    float sunDistance;
    float4 sun=AG_SunRay(atlas,vCamPos,ray,AG_Center(),AG_Radius(),
        AG_SunDirection(),sunDistance);
    bool moonInFront=moonDistance>0.0f && moonDistance<earthDistance && moon.a>0.0f;
    bool sunInFront=sunDistance>0.0f && sunDistance<earthDistance && sun.a>0.0f;

    if (moonInFront && sunInFront)
    {
        if (sunDistance<moonDistance)
        {
            color=lerp(color,moon.rgb,moon.a*fade);
            color=lerp(color,sun.rgb,sun.a*solarFade);
        }
        else
        {
            color=lerp(color,sun.rgb,sun.a*solarFade);
            color=lerp(color,moon.rgb,moon.a*fade);
        }
    }
    else if (moonInFront) color=lerp(color,moon.rgb,moon.a*fade);
    else if (sunInFront) color=lerp(color,sun.rgb,sun.a*solarFade);
    return color;
}

float3 AG_BaseCompositeMoon(in sampler2D atlas,float3 color,float3 carrier,float earthDistance)
{
    float fade=AG_OrbitalSceneFade();
    if (fade<=0.0f) return color;
    float3 ray=AG_SafeNormalize(carrier-vCamPos);
    float moonDistance;
    float4 moon=AG_MoonRay(atlas,vCamPos,ray,AG_Center(),AG_Radius(),
        AG_GeographicAxisDirection(0.0f,0.0f),
        AG_GeographicAxisDirection(AG_PI*0.5f,5.0f*AG_DEGREES),
        CMG_SunOffset(AG_Radius(),AG_SunDirection()),1.0f,
        AG_AnimationTime()+95.0f,600.0f,moonDistance);
    return AG_CompositeOrbitalBodies(atlas,color,ray,earthDistance,moon,moonDistance);
}

// Borders and names are separate draws. Hide them where the near side of the
// Moon sits in front of their actual projected point, preserving the UI layer.
float AG_MoonOverlayVisibility(float3 flat)
{
    float fade=AG_OrbitalSceneFade();
    if (fade<=0.0f) return 1.0f;
    float3 surfacePoint=AG_Surface(flat);
    float3 ray=normalize(surfacePoint-vCamPos);
    float surfaceDistance=length(surfacePoint-vCamPos);
    float3 center;
    float radius,distance;
    AG_OrbitalMoonGeometry(center,radius);
    bool moonHit=AG_MoonRaySphereHit(vCamPos,ray,center,radius,distance);
    bool moonInFront=moonHit && distance<surfaceDistance;

    float3 sunCenter,sunNormal;
    float sunRadius,sunDistance;
    AG_SunGeometry(AG_Center(),AG_Radius(),AG_SunDirection(),sunCenter,sunRadius);
    bool sunHit=AG_SunRaySphereHit(vCamPos,ray,sunCenter,sunRadius,sunDistance,sunNormal);
    bool sunInFront=sunHit && sunDistance<surfaceDistance;
    float visibility=moonInFront ? 1.0f-fade : 1.0f;
    if (sunInFront) visibility=min(visibility,1.0f-smoothstep(0.0f,0.40f,fade));
    return visibility;
}

float AG_OrbitalNightness(float3 flat)
{
    float a=AG_Amount();
    if (a<=0.55f) return 0.0f;
    float day=AG_Daylight(AG_SurfaceNormal(flat),AG_SunDirection());
    return smoothstep(0.55f,0.95f,a)*(1.0f-day);
}
#endif
]]
