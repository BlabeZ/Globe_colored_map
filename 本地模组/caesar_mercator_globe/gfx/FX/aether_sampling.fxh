Includes = { "aether_texture_compat.fxh" }

Code
[[
#ifndef AETHER_HIGH_RESOLUTION_SAMPLING
#define AETHER_HIGH_RESOLUTION_SAMPLING
#define AG_ATLAS_WIDTH 5632.0f
#define AG_ATLAS_HEIGHT 4096.0f
#define AG_ATLAS_HALF_HEIGHT 2048.0f
#define AG_ATLAS_MAX_LOD 9.0f

#ifdef PIXEL_SHADER
// Longitude derivatives must be unwrapped before selecting a footprint.
float4 AG_FilteredAtlas(in sampler2D atlas,float2 uv,float lowerBand)
{
    float2 dx=ddx(uv),dy=ddy(uv);
    dx.x-=floor(dx.x+0.5f);dy.x-=floor(dy.x+0.5f);
    float2 mx=dx*float2(AG_ATLAS_WIDTH,AG_ATLAS_HEIGHT);
    float2 my=dy*float2(AG_ATLAS_WIDTH,AG_ATLAS_HEIGHT);
    float xx=dot(mx,mx),yy=dot(my,my);
    float major=max(xx,yy),minor=max(min(xx,yy),1.0f);
    // Two short taps along the long footprint retain oblique coast detail.
    // Isotropic single-tap LOD blurred both dimensions at the limb.
    float lod=clamp(0.5f*log2(max(minor,major*0.25f)),0.0f,AG_ATLAS_MAX_LOD);
    float guard=exp2(ceil(lod))*0.5f/AG_ATLAS_HEIGHT;
    float low=lowerBand*0.5f+guard,high=lowerBand*0.5f+0.5f-guard;
    float2 spread=(xx>=yy?dx:dy)*0.25f;
    float2 a=float2(frac(uv.x-spread.x),clamp(uv.y-spread.y,low,high));
    float2 b=float2(frac(uv.x+spread.x),clamp(uv.y+spread.y,low,high));
    return (AG_StorageLod(atlas,float4(a,0,lod))+AG_StorageLod(atlas,float4(b,0,lod)))*0.5f;
}
#endif
#endif
]]
