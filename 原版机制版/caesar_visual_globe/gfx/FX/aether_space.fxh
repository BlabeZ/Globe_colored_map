Code
[[
#ifndef AETHER_SPACE_FIELD
#define AETHER_SPACE_FIELD
// Sparse brighter stars complement the fine background field. Both layers
// use fixed celestial directions, continuous footprints and no time shimmer.
float3 AG_StellarAccents(float3 ray)
{
    float3 grid=ray*92.0f;
    float3 p=frac(floor(grid)*float3(0.1031f,0.1030f,0.0973f));
    p+=dot(p,p.yxz+33.33f);
    float h=frac((p.x+p.y)*p.z);
    float3 cell=frac(grid)-0.5f;
    float r2=dot(cell,cell);
    float variance=0.01f;
#ifdef PIXEL_SHADER
    float3 dx=ddx(grid),dy=ddy(grid);
    variance=max(dot(dx,dx),dot(dy,dy));
#endif
    float inv=1.0f/(0.0144f+0.16f*variance);
    float core=exp2(-r2*inv)*min(1.0f,0.0144f*inv);
    float glow=exp2(-r2/(0.036f+0.16f*variance))*0.055f;
    float edge=1.0f-smoothstep(0.34f,0.49f,sqrt(r2));
    float gain=lerp(1.35f,2.15f,frac(h*53.7f));
    float3 tint=lerp(float3(0.73f,0.84f,1.0f),float3(1.0f,0.86f,0.68f),frac(h*97.0f));
    return tint*(core+glow)*edge*step(0.992f,h)*gain;
}

// A direction-fixed field. Neither animation time nor zoom changes a star's
// celestial location. Derivative-sized edges keep subpixel stars restrained.
float3 AG_Starfield(float3 ray)
{
    float longitude=atan2(ray.z,ray.x)*0.1591549431f+0.5f;
    float latitude=asin(clamp(ray.y,-1.0f,1.0f))*0.3183098862f+0.5f;
    float2 grid=float2(longitude,latitude)*float2(640.0f,320.0f);
    float2 id=floor(grid);
    float h=frac(sin(dot(id,float2(127.1f,311.7f)))*43758.5453f);
    float2 cell=frac(grid)-0.5f+(float2(frac(h*17.3f),frac(h*43.1f))-0.5f)*0.45f;
#ifdef PIXEL_SHADER
    float width=clamp(max(fwidth(grid.x),fwidth(grid.y)),0.035f,0.55f);
#else
    float width=0.10f;
#endif
    float star=step(0.992f,h)*(1.0f-smoothstep(0.055f,0.055f+width*0.7f,length(cell)));
    star*=min(1.0f,0.25f/max(width,0.035f));
    float band=dot(ray,float3(0.3100f,0.6500f,0.6938f));
    float dust=0.60f+0.20f*sin(ray.x*23.0f+ray.z*17.0f)+0.20f*sin(ray.y*47.0f-ray.x*19.0f);
    float galaxy=exp2(-band*band*95.0f)*dust;
    float3 base=float3(0.010f,0.017f,0.031f)+galaxy*float3(0.007f,0.009f,0.015f);
    float3 stellar=lerp(float3(0.62f,0.76f,1.0f),float3(1.0f,0.84f,0.66f),frac(h*97.0f));
    return base+stellar*star*0.78f+AG_StellarAccents(ray);
}

// Sparse Gaussian points in a 3-D direction grid. Each point fades to zero
// before its cell edge, so the field has no cube-face or longitude seam.
// A screen-footprint variance approximates the filter for subpixel stars.
float3 AG_StarfieldFast(float3 ray)
{
    float3 grid=ray*320.0f;
    float3 p=frac(floor(grid)*float3(0.1031f,0.1030f,0.0973f));
    p+=dot(p,p.yxz+33.33f);
    float h=frac((p.x+p.y)*p.z);
    float3 cell=frac(grid)-0.5f;
#ifdef PIXEL_SHADER
    float3 gx=ddx(grid),gy=ddy(grid);
    float variance=max(dot(gx,gx),dot(gy,gy));
#else
    float variance=0.01f;
#endif
    float invVariance=1.0f/(0.0064f+0.18f*variance);
    float star=step(0.982f,h)*exp2(-dot(cell,cell)*invVariance*0.84f)
        *min(1.0f,0.0064f*invVariance);
    float band=dot(ray,float3(0.3100f,0.6500f,0.6938f));
    float galaxy=exp2(-band*band*95.0f)*(0.65f+0.12f*ray.x-0.08f*ray.z);
    float3 base=float3(0.010f,0.017f,0.031f)+galaxy*float3(0.007f,0.009f,0.015f);
    float3 stellar=lerp(float3(0.62f,0.76f,1.0f),float3(1.0f,0.84f,0.66f),frac(h*97.0f));
    float magnitude=lerp(0.55f,1.15f,frac(h*41.7f));
    return base+stellar*star*2.25f*magnitude+AG_StellarAccents(ray);
}
#endif
]]
