Code
[[
#ifndef AETHER_PACKED_CUBE_FXH
#define AETHER_PACKED_CUBE_FXH

// A 2048x2048 six-face BC3 cubemap stores three smaller cubemaps per face.
// Rectangles are normalized in D3D face UV coordinates: reflection uses the
// centered 1024-square upper band; Earth and cloud use isolated 1024 squares.
static const float4 AG_CUBE_REFLECTION_RECT = float4(0.00,0.00,0.50,0.50);
static const float4 AG_CUBE_EARTH_RECT     = float4(0.50,0.50,0.50,0.50);
static const float4 AG_CUBE_CLOUD_RECT     = float4(0.00,0.50,0.50,0.50);
static const float AG_CUBE_FACE_SIZE = 2048.0;

float2 AG_CubeFaceUV(float3 direction)
{
    float3 a = abs(direction);
    float sc;
    float tc;
    float major;
    if (a.x >= a.y && a.x >= a.z)
    {
        major = max(a.x,1.0e-20);
        if (direction.x >= 0.0) { sc = -direction.z; tc = -direction.y; }
        else                    { sc =  direction.z; tc = -direction.y; }
    }
    else if (a.y >= a.z)
    {
        major = max(a.y,1.0e-20);
        if (direction.y >= 0.0) { sc = direction.x; tc =  direction.z; }
        else                    { sc = direction.x; tc = -direction.z; }
    }
    else
    {
        major = max(a.z,1.0e-20);
        if (direction.z >= 0.0) { sc =  direction.x; tc = -direction.y; }
        else                    { sc = -direction.x; tc = -direction.y; }
    }
    return 0.5 * float2(sc / major + 1.0, tc / major + 1.0);
}

float3 AG_CubeBandDirection(float3 direction, float4 rect, float lod, float bandSize)
{
    float3 a = abs(direction);
    float sc;
    float tc;
    float major;
    float3 faceAxis;
    if (a.x >= a.y && a.x >= a.z)
    {
        major = max(a.x,1.0e-20);
        if (direction.x >= 0.0) { sc = -direction.z; tc = -direction.y; faceAxis = float3( 1.0,0.0,0.0); }
        else                    { sc =  direction.z; tc = -direction.y; faceAxis = float3(-1.0,0.0,0.0); }
    }
    else if (a.y >= a.z)
    {
        major = max(a.y,1.0e-20);
        if (direction.y >= 0.0) { sc = direction.x; tc =  direction.z; faceAxis = float3(0.0, 1.0,0.0); }
        else                    { sc = direction.x; tc = -direction.z; faceAxis = float3(0.0,-1.0,0.0); }
    }
    else
    {
        major = max(a.z,1.0e-20);
        if (direction.z >= 0.0) { sc =  direction.x; tc = -direction.y; faceAxis = float3(0.0,0.0, 1.0); }
        else                    { sc = -direction.x; tc = -direction.y; faceAxis = float3(0.0,0.0,-1.0); }
    }

    float2 uv = 0.5 * float2(sc / major + 1.0, tc / major + 1.0);
    float localGuard = min(0.49,0.5 * exp2(ceil(lod)) / bandSize);
    uv = clamp(uv,float2(localGuard,localGuard),float2(1.0-localGuard,1.0-localGuard));
    float2 packedUV = rect.xy + uv * rect.zw;
    float2 packedST = packedUV * 2.0 - 1.0;

    // Construct a direction whose D3D cubemap lookup lands on the requested
    // per-face rectangle. Its sign and dominant axis remain unchanged.
    if (abs(faceAxis.x) > 0.5)
    {
        if (faceAxis.x > 0.0) return float3( 1.0,-packedST.y,-packedST.x);
        else                  return float3(-1.0,-packedST.y, packedST.x);
    }
    if (abs(faceAxis.y) > 0.5)
    {
        if (faceAxis.y > 0.0) return float3(packedST.x, 1.0, packedST.y);
        else                  return float3(packedST.x,-1.0,-packedST.y);
    }
    if (faceAxis.z > 0.0) return float3( packedST.x,-packedST.y, 1.0);
    else                  return float3(-packedST.x,-packedST.y,-1.0);
}

float AG_CubeBandLod(float3 direction, float bandSize, float maxLod)
{
    // Differentiate the selected face's gnomonic coordinates from continuous
    // direction derivatives. This remains stable when a screen quad crosses a
    // cubemap seam, where ddx(faceUV) itself would be discontinuous.
    float3 d = normalize(direction);
    float3 dx = ddx(d);
    float3 dy = ddy(d);
    float3 a = abs(d);
    float sc,tc,major,dscx,dtcx,dmx,dscy,dtcy,dmy;
    if (a.x >= a.y && a.x >= a.z)
    {
        if (d.x >= 0.0)
        {
            major=d.x; sc=-d.z; tc=-d.y;
            dscx=-dx.z; dtcx=-dx.y; dmx=dx.x;
            dscy=-dy.z; dtcy=-dy.y; dmy=dy.x;
        }
        else
        {
            major=-d.x; sc=d.z; tc=-d.y;
            dscx=dx.z; dtcx=-dx.y; dmx=-dx.x;
            dscy=dy.z; dtcy=-dy.y; dmy=-dy.x;
        }
    }
    else if (a.y >= a.z)
    {
        if (d.y >= 0.0)
        {
            major=d.y; sc=d.x; tc=d.z;
            dscx=dx.x; dtcx=dx.z; dmx=dx.y;
            dscy=dy.x; dtcy=dy.z; dmy=dy.y;
        }
        else
        {
            major=-d.y; sc=d.x; tc=-d.z;
            dscx=dx.x; dtcx=-dx.z; dmx=-dx.y;
            dscy=dy.x; dtcy=-dy.z; dmy=-dy.y;
        }
    }
    else
    {
        if (d.z >= 0.0)
        {
            major=d.z; sc=d.x; tc=-d.y;
            dscx=dx.x; dtcx=-dx.y; dmx=dx.z;
            dscy=dy.x; dtcy=-dy.y; dmy=dy.z;
        }
        else
        {
            major=-d.z; sc=-d.x; tc=-d.y;
            dscx=-dx.x; dtcx=-dx.y; dmx=-dx.z;
            dscy=-dy.x; dtcy=-dy.y; dmy=-dy.z;
        }
    }
    float inverseSquare = 0.5 / max(major * major,1.0e-20);
    float2 gx = float2(dscx * major - sc * dmx,dtcx * major - tc * dmx) * inverseSquare * bandSize;
    float2 gy = float2(dscy * major - sc * dmy,dtcy * major - tc * dmy) * inverseSquare * bandSize;
    float footprintSquared = max(dot(gx,gx),dot(gy,gy));
    return clamp(0.5 * log2(max(1.0,footprintSquared)),0.0,maxLod);
}

float4 AG_SamplePackedReflectionAtLod(in samplerCUBE packedCube,float3 direction,float lod)
{
    float3 mapped = AG_CubeBandDirection(direction,AG_CUBE_REFLECTION_RECT,lod,1024.0);
    float4 sampleColor = texCUBElod(packedCube,float4(mapped,lod));
    // Vanilla reflection is DXT1; its rare transparent-black selectors are
    // represented by BC3 alpha in the packed reflection band.
    sampleColor.rgb *= sampleColor.a;
    return sampleColor;
}

float4 AG_SamplePackedReflection(in samplerCUBE packedCube,float3 direction)
{
    // Reflection is left-aligned so its 1024-square tile stays BC-block aligned
    // through LOD 8. LOD 9 and 10 contain isolated 2x2 and 1x1 source tails.
    float lod = AG_CubeBandLod(direction,1024.0,10.0);
    return AG_SamplePackedReflectionAtLod(packedCube,direction,lod);
}

float4 AG_SamplePackedEarthAtLod(in samplerCUBE packedCube,float3 direction,float lod)
{
    float3 mapped = AG_CubeBandDirection(direction,AG_CUBE_EARTH_RECT,lod,1024.0);
    return texCUBElod(packedCube,float4(mapped,lod));
}

float4 AG_SamplePackedEarth(in samplerCUBE packedCube,float3 direction)
{
    float lod = AG_CubeBandLod(direction,1024.0,8.0);
    return AG_SamplePackedEarthAtLod(packedCube,direction,lod);
}

float AG_SamplePackedCloudAtLod(in samplerCUBE packedCube,float3 direction,float lod)
{
    float3 mapped = AG_CubeBandDirection(direction,AG_CUBE_CLOUD_RECT,lod,1024.0);
    return texCUBElod(packedCube,float4(mapped,lod)).a;
}

float AG_SamplePackedCloud(in samplerCUBE packedCube,float3 direction)
{
    float lod = AG_CubeBandLod(direction,1024.0,8.0);
    return AG_SamplePackedCloudAtLod(packedCube,direction,lod);
}

#endif
]]
