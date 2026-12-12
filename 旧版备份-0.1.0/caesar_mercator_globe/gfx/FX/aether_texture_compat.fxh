Code
[[
#ifndef AETHER_TEXTURE_STORAGE_COMPAT
#define AETHER_TEXTURE_STORAGE_COMPAT
// Logical atlas coordinates are independent of power-of-two DDS storage.
static const float2 AG_STORAGE_SCALE=float2(0.6875f,1.0f);
float4 AG_StorageLod(in sampler2D atlas,float4 coordinate)
{
    coordinate.xy=float2(frac(coordinate.x),coordinate.y)*AG_STORAGE_SCALE;
    return tex2Dlod(atlas,coordinate);
}
#ifdef PIXEL_SHADER
float4 AG_StorageGrad(in sampler2D atlas,float2 uv,float2 dx,float2 dy)
{
    return tex2Dgrad(atlas,float2(frac(uv.x),uv.y)*AG_STORAGE_SCALE,dx*AG_STORAGE_SCALE,dy*AG_STORAGE_SCALE);
}
float4 AG_StorageSample(in sampler2D atlas,float2 uv)
{
    float2 dx=ddx(uv),dy=ddy(uv);
    dx.x-=floor(dx.x+0.5f);dy.x-=floor(dy.x+0.5f);
    return AG_StorageGrad(atlas,uv,dx,dy);
}
#endif
#endif
]]
