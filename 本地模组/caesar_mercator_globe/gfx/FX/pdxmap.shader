## Includes

Includes = { "aether_texture_compat.fxh" 
	"constants.fxh"
	"standardfuncsgfx.fxh"
	"aether_globe.fxh"
	"aether_visual020.fxh"
	"aether_moon_scene.fxh"
	"aether_sun_scene.fxh"
	"aether_orbit.fxh"
	"aether_aurora.fxh"
	"aether_scene020.fxh"
	"aether_atmosphere.fxh"
	"aether_space.fxh"
	"aether_materials.fxh"
	"aether_weather.fxh"
	"aether_ocean.fxh"
	"pdxmap.fxh"
	"shadow.fxh"
}


## Samplers

VertexShader =
{
	Samplers = 
	{
		HeightMap =
		{
			AddressV = "Wrap"
			MagFilter = "Point"
			AddressU = "Wrap"
			Index = 0
			MipFilter = "Linear"
			MinFilter = "Linear"
		}
	}
}

PixelShader = 
{
	Samplers = 
	{
		TerrainDiffuse = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 0
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		HeightNormal = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 1
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		TerrainColorTint = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 2
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		TerrainColorTintSecond = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 3
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		TerrainNormal = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 4
			MipFilter = "Point"
			MinFilter = "Linear"
		}

		TerrainIDMap = 
		{
			AddressV = "Clamp"
			MagFilter = "Point"
			AddressU = "Clamp"
			Index = 5
			MipFilter = "None"
			MinFilter = "Point"
		}

		IndirectionMap =
		{
			AddressV = "Clamp"
			MagFilter = "Point"
			AddressU = "Clamp"
			Index = 7
			MipFilter = "Point"
			MinFilter = "Point"
		}

		FoWTexture = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 8
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		FoWDiffuse = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 9
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		OccupationMask = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 10
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		ProvinceColorMap = 
		{
			AddressV = "Clamp"
			MagFilter = "Point"
			AddressU = "Clamp"
			Index = 11
			MipFilter = "Point"
			MinFilter = "Point"
		}

		ShadowMap = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 12
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		TITexture = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 13
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		MudTexture = 
		{
			AddressV = "Clamp"
			MagFilter = "Linear"
			AddressU = "Clamp"
			Index = 14
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		MudDiffuse =
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 15
			MipFilter = "Linear"
			MinFilter = "Linear"
		}
	}
}

## Vertex Structs

VertexStruct VS_INPUT_TERRAIN_NOTEXTURE
{
    float4 position			: POSITION;
	float2 height			: TEXCOORD0;
};

VertexStruct VS_OUTPUT_TERRAIN
{
    float4 position			: PDX_POSITION;
	float2 uv				: TEXCOORD0;
	float2 uv2				: TEXCOORD1;
	float3 prepos 			: TEXCOORD2;
	float4 vShadowProj		: TEXCOORD3;
	float4 vScreenCoord		: TEXCOORD4;
	float3 agCarrier : TEXCOORD5;
};

## Constant Buffers

## Shared Code

Code
[[
static const float3 GREYIFY = float3( 0.2, 0.7, 0.07 );
static const float NUM_TILES = 4.0f;
static const float TEXELS_PER_TILE = 512.0f;
static const float ATLAS_TEXEL_POW2_EXPONENT= 11.0f;
static const float TERRAIN_WATER_CLIP_HEIGHT = 3.0f;
static const float TERRAIN_UNDERWATER_CLIP_HEIGHT = 3.0f;

#ifdef TERRAIN_SHADER
	#ifdef COLOR_SHADER
		#define TERRAIN_AND_COLOR_SHADER
	#endif
#endif

float mipmapLevel( float2 uv )
{
#ifdef PDX_OPENGL

	#ifdef NO_SHADER_TEXTURE_LOD
		return 1.0f;
	#else

		#ifdef	PIXEL_SHADER
			float dx = fwidth( uv.x * TEXELS_PER_TILE );
			float dy = fwidth( uv.y * TEXELS_PER_TILE );
		    float d = max( dot(dx, dx), dot(dy, dy) );
			return 0.5 * log2( d );
		#else
			return 3.0f;
		#endif //PIXEL_SHADER

	#endif // NO_SHADER_TEXTURE_LOD

#else
    float2 dx = ddx( uv * TEXELS_PER_TILE );
    float2 dy = ddy( uv * TEXELS_PER_TILE );
    float d = max( dot(dx, dx), dot(dy, dy) );
    return 0.6f * log2( d );
#endif //PDX_OPENGL
}

float4 sample_terrain( float IndexU, float IndexV, float2 vTileRepeat, float vMipTexels, float lod, float vTiles )
{
	vTileRepeat = frac( vTileRepeat );

#ifdef NO_SHADER_TEXTURE_LOD
	vTileRepeat *= 0.96;
	vTileRepeat += 0.01;
#endif
	
	float vTexelsPerTile = vMipTexels / vTiles;

	vTileRepeat *= ( vTexelsPerTile - 1.0f ) / vTexelsPerTile;
	return float4( ( float2( IndexU, IndexV ) + vTileRepeat ) / vTiles + 0.5f / vMipTexels, 0.0f, lod );
}

void calculate_index( float4 IDs, out float4 IndexU, out float4 IndexV, out float vAllSame )
{
	IDs *= 255.0f;
	vAllSame = saturate( IDs.z - 98.0f ); // we've added 100 to first if all IDs are same
	IDs -= vAllSame * 100.0f;

	IndexV = trunc( ( IDs + 0.5f ) / NUM_TILES );
	IndexU = trunc( IDs - ( IndexV * NUM_TILES ) + 0.5f );
}

#ifdef PIXEL_SHADER

// Match the engine's bilinear province lookup while consuming one row at a
// time. GetProvinceColorSampled materializes all four RGBA taps before lerp;
// doing the same lerps incrementally lowers peak pixel-shader temporaries.
float4 AG_GetProvinceColorSampled(float2 Coord, in sampler2D IndirectionMap,
    float2 IndirectionMapSize, in sampler2D ColorMap, float2 ColorMapSize, float TextureIndex)
{
    float2 Pixel = Coord * IndirectionMapSize + 0.5;
    float2 InvTextureSize = 1.0 / IndirectionMapSize;
    float2 FracCoord = frac(Pixel);
    Pixel = floor(Pixel) / IndirectionMapSize - InvTextureSize / 2.0;
    float4 row0 = lerp(
        GetProvinceColor(Pixel, IndirectionMap, ColorMap, ColorMapSize, TextureIndex),
        GetProvinceColor(Pixel + float2(InvTextureSize.x, 0.0), IndirectionMap, ColorMap, ColorMapSize, TextureIndex),
        FracCoord.x);
    float4 row1 = lerp(
        GetProvinceColor(Pixel + float2(0.0, InvTextureSize.y), IndirectionMap, ColorMap, ColorMapSize, TextureIndex),
        GetProvinceColor(Pixel + InvTextureSize, IndirectionMap, ColorMap, ColorMapSize, TextureIndex),
        FracCoord.x);
    return lerp(row0, row1, FracCoord.y);
}

float3 CaesarPoliticalColor(float3 terrain, float3 owner, float edge)
{
    float ratio = lerp(0.1f, 0.5f, saturate(vCamPos.y / 7200.0f));
    float3 desaturated = lerp(terrain, dot(terrain, GREYIFY).xxx, ratio);
    float3 fill = lerp(desaturated, owner, ratio);
    return lerp(fill, owner * (0.85f - ratio), edge);
}

float3 calculate_secondary( float2 uv, float3 vColor, float2 vPos )
{
	float4 vSample = AG_GetProvinceColorSampled( uv, IndirectionMap, ProvinceIndirectionMapSize, ProvinceColorMap,
											 ProvinceColorMapSize, 1 );
	float4 vMask = tex2D( OccupationMask, vPos / 11.0f ).rgba; //  8.0f occupation lines scale
	return lerp( vColor, vSample.rgb, saturate( vSample.a * vMask.a ) );
}

float3 calculate_secondary_compressed( float2 uv, float3 vColor, float2 vPos )
{
	float4 vMask = tex2D( OccupationMask, vPos / 11.0 ).rgba; //  8.0f occupation lines terrain scale 

	// Point sample the color of this province. 
	float4 vSecondary = AG_GetProvinceColorSampled( uv, IndirectionMap, ProvinceIndirectionMapSize, ProvinceColorMap,
												ProvinceColorMapSize, 1 );

	const int nDivisor = 6;
	int3 vTest = int3(vSecondary.rgb * 255.0);
	
	int3 RedParts = int3( vTest / ( nDivisor * nDivisor ) );
	vTest -= RedParts * ( nDivisor * nDivisor );

	int3 GreenParts = int3( vTest / nDivisor );
	vTest -= GreenParts * nDivisor;

	int3 BlueParts = int3( vTest );

	float3 vSecondColor = 
		  float3( RedParts.x, GreenParts.x, BlueParts.x ) * vMask.b
		+ float3( RedParts.y, GreenParts.y, BlueParts.y ) * vMask.g
		+ float3( RedParts.z, GreenParts.z, BlueParts.z ) * vMask.r;

	vSecondary.a -= 0.5 * saturate( saturate( frac( vPos.x / 2.0 ) - 0.7 ) * 10000.0 );
	vSecondary.a = saturate( saturate( vSecondary.a ) * 3.0 ) * vMask.a;
	return vColor * ( 1.0 - vSecondary.a ) + ( vSecondColor / float(nDivisor) ) * vSecondary.a;
}

bool GetFoWAndTI( float3 PrePos, out float4 vFoWColor, out float4 vMonsoonColor, out float TI, out float4 vTIColor )
{
	vFoWColor = GetFoWColor( PrePos, FoWTexture);	
	vMonsoonColor = GetFoWColor( PrePos, MudTexture);
	TI = GetTI( vFoWColor );	
	vTIColor = GetTIColor( PrePos, TITexture );
	return ( TI - 0.99f ) * 1000.0f <= 0.0f;
}

float3 CalcNormalForLighting( float3 InputNormal, float3 TerrainNormal )
{
	TerrainNormal = normalize( TerrainNormal );

	//Calculate normal
	float3 zaxis = InputNormal;
	float3 xaxis = cross( zaxis, float3( 0, 0, 1 ) ); //tangent
	xaxis = normalize( xaxis );
	float3 yaxis = cross( xaxis, zaxis ); //bitangent
	yaxis = normalize( yaxis );
	return xaxis * TerrainNormal.x + zaxis * TerrainNormal.y + yaxis * TerrainNormal.z;
}
#endif // PIXEL_SHADER
]]

Code
[[

#ifdef PIXEL_SHADER
float4 AG_UnifiedPoleChart(
    float3 flat, float3 normal, inout float geographicLatitude,
    float4 nativeSurface, float nativeLod,
    in sampler2D atlasFirst, in sampler2D atlasSecond, float seasonLerp)
{
    float blend=AG_ExteriorChartBlend(flat);
    [branch] if (blend<=0.0f) return nativeSurface;
    float2 geography=AG_PhysicalGlobeCoordinates(normal);
    // The native crop ends at the chart's geographic latitude, not
    // the bent normal's physical latitude. Keep that C1 latitude everywhere;
    // the alternative could crossfade 80N to 40N in a 32-unit boundary strip.
    geography.y=geographicLatitude;
    float2 uv=float2(geography.x,0.75f-geography.y/(2.0f*AG_PI));
    float lod=nativeLod;
    float guard=exp2(ceil(lod))*0.5f/AG_ATLAS_HEIGHT;
    uv.y=clamp(uv.y,0.5f+guard,1.0f-guard);
    float4 polar=lerp(AG_StorageLod(atlasFirst,float4(uv,0,lod)),
        AG_StorageLod(atlasSecond,float4(uv,0,lod)),seasonLerp);
    // Mix complete precomposed RGBA once. This includes polar land and ice;
    // neither is removed to create a hole or resampled by another chart.
    return lerp(nativeSurface,polar,blend);
}


// Continue the same geographic weather/exposure onto native close terrain.
// This avoids a cloud cutoff or night-to-day jump when the atlas hands back.
float3 AG_NativeWeatherBridge(float3 color,float3 flat)
{
    float3 sampling=AG_SamplingPosition(flat,float3(0,1,0));
    float day=AG_GeographicDaylight(sampling);
    float exposure=lerp(1.0f,AG_NIGHT_FLOOR+(1.0f-AG_NIGHT_FLOOR)*day,AG_MapLightAmount());
    color*=exposure;
    float fade=AG_CloudZoomVisibility();
    if (fade<=0.0f) return color;
    // This pass only draws the native crop (-60..80 degrees). It cannot
    // reach a polar extension, so do not inline the much larger cap solver.
    float latitude=AG_ChartLatitude(sampling.z);
    float2 uv,unused;float weight,modulation;
    AG_CloudGeographicCoordinates(frac(sampling.x/MAP_SIZE_X)*(2.0f*AG_PI),
        latitude,AG_AnimationTime(),uv,unused,weight,modulation);
    float2 dx=ddx(uv),dy=ddy(uv);
    dx.x-=floor(dx.x+0.5f);dy.x-=floor(dy.x+0.5f);
    dx*=float2(AG_ATLAS_WIDTH,AG_ATLAS_HEIGHT);dy*=float2(AG_ATLAS_WIDTH,AG_ATLAS_HEIGHT);
    float lod=clamp(0.5f*log2(max(1.0f,max(dot(dx,dx),dot(dy,dy)))),0.0f,AG_ATLAS_MAX_LOD);
    float guard=exp2(ceil(lod))*0.5f/AG_ATLAS_HEIGHT;
    uv.y=clamp(uv.y,guard,0.5f-guard);
    float density=saturate(AG_StorageLod(TerrainColorTint,float4(uv,0,lod)).a*modulation);
    float pole=1.0f;
    float cloud=density*AG_CLOUD_STRENGTH*fade*pole*lerp(0.58f,1.0f,AG_MaterialAmount());
#ifdef COLOR_SHADER
    cloud*=0.52f;
#endif
    float3 cloudColor=lerp(float3(0.22f,0.25f,0.29f),float3(0.97f,0.97f,0.94f),lerp(1.0f,day,AG_MapLightAmount()));
    return lerp(color,cloudColor,cloud);
}

float4 AG_SurfacePixel(float3 flat, float3 normal, float3 hit,float3 nativeRGB,float nativeWeight)
{
    // The lower half is a complete globe atlas, with native terrain joined to
    // polar geography before rendering. No special cap shader or edge extrusion.
    float3 samplingPosition = AG_SamplingPosition(flat,normal);
    float latitude = AG_SurfaceLatitude(samplingPosition);
    float atlasV = clamp(0.5 - latitude / AG_PI, 0.5 / AG_ATLAS_HALF_HEIGHT, 1.0 - 0.5 / AG_ATLAS_HALF_HEIGHT);
    float2 atlasUV = float2(frac(samplingPosition.x / MAP_SIZE_X), 0.5 + atlasV * 0.5);
    float2 gradX = ddx(atlasUV);
    float2 gradY = ddy(atlasUV);
    gradX.x -= floor(gradX.x + 0.5);
    gradY.x -= floor(gradY.x + 0.5);
    float longitudeFootprint = max(abs(gradX.x),abs(gradY.x));
    // Longitude is singular at a pole. Its angular derivative must not select
    // an isotropic mip averaging ice with land thousands of km farther south.
    float polar = smoothstep(78.0,85.0,abs(latitude)/AG_DEGREES);
    float latitudeMetric = max(0.015,cos(latitude));
    gradX *= float2(AG_ATLAS_WIDTH*latitudeMetric,AG_ATLAS_HEIGHT);
    gradY *= float2(AG_ATLAS_WIDTH*latitudeMetric,AG_ATLAS_HEIGHT);
    float lod = clamp(0.5*log2(max(1.0,max(dot(gradX,gradX),dot(gradY,gradY)))),0.0,AG_ATLAS_MAX_LOD);
    lod = min(lod,lerp(AG_ATLAS_MAX_LOD,3.0f,polar));
    float guard = exp2(ceil(lod))*0.5/AG_ATLAS_HEIGHT;
    atlasUV.y = clamp(atlasUV.y,0.5+guard,1.0-guard);
    float4 surface = lerp(AG_FilteredAtlas(TerrainColorTint,atlasUV,1.0f),
        AG_FilteredAtlas(TerrainColorTintSecond,atlasUV,1.0f),
        vBorderLookup_HeightScale_UseMultisample_SeasonLerp.w);
    // Approximate anisotropic longitude filtering at fixed latitude. These
    // samples never pull lower-latitude continents into the polar footprint.
    float spread = min(0.5,longitudeFootprint*0.5)*polar;
    // Outside the polar band these taps are identical to the center sample.
    // Explicit-LOD reads are safe in this branch; derivatives stay above it.
    if (polar > 0.0)
    {
        float4 leftSurface = lerp(AG_StorageLod(TerrainColorTint,float4(frac(atlasUV.x-spread),atlasUV.y,0.0,lod)),
            AG_StorageLod(TerrainColorTintSecond,float4(frac(atlasUV.x-spread),atlasUV.y,0.0,lod)),
            vBorderLookup_HeightScale_UseMultisample_SeasonLerp.w);
        float4 rightSurface = lerp(AG_StorageLod(TerrainColorTint,float4(frac(atlasUV.x+spread),atlasUV.y,0.0,lod)),
            AG_StorageLod(TerrainColorTintSecond,float4(frac(atlasUV.x+spread),atlasUV.y,0.0,lod)),
            vBorderLookup_HeightScale_UseMultisample_SeasonLerp.w);
        surface = surface*0.5+(leftSurface+rightSurface)*0.25;
    }
    surface=AG_UnifiedPoleChart(flat,normal,latitude,surface,lod,
        TerrainColorTint,TerrainColorTintSecond,
        vBorderLookup_HeightScale_UseMultisample_SeasonLerp.w);
    // RGB is precomposed ONCE with exactly the same alpha used for political
    // fill. Multiplying that RGB by land again creates a displaced soft fringe.
    float actualLand=saturate(surface.a);
    // Coverage is geographic. The same coastline survives every zoom;
    // curvature changes its projection, never which pixels are land or ice.
    float land=actualLand;
    float3 oceanAlbedo=AG_RefinedOceanAlbedo(flat,float3(0,0,0));
    float frozen=smoothstep(0.25f,0.50f,surface.r)*(1.0f-actualLand)
        *smoothstep(65.0f,78.0f,abs(latitude)/AG_DEGREES);
    float3 color=surface.rgb;
    float luma=dot(color,float3(0.2126f,0.7152f,0.0722f));
    color=lerp(float3(luma,luma,luma),color,0.96f)*0.96f;
    // Ice brightness is already in the seasonal RGB above. A second
    // physical-latitude fade produced a circular dark rim and moving ice edge.
    float relief = 1.0;
    float visibility = 1.0;
    float cloudStrength = 1.0;
    float ti = 1.0;
    float inside = step(0.0,flat.z) * step(flat.z,MAP_SIZE_Y);
    if (inside > 0.5)
    {
        float2 mapUV = (flat.xz + 0.5) / float2(MAP_SIZE_X, MAP_SIZE_Y);
        float2 normalUV = float2(mapUV.x,1.0-mapUV.y) * float2(MAP_POW2_X,MAP_POW2_Y);
        float4 fow = GetFoWColor(flat,FoWTexture);
        ti = GetTI(fow);
        float boundaryBlend = smoothstep(0.0,2.0,min(flat.z,MAP_SIZE_Y-flat.z));
        float materialContour=1.0f;
        #ifdef COLOR_SHADER
            float4 province = AG_GetProvinceColorSampled(mapUV, IndirectionMap,
                ProvinceIndirectionMapSize,ProvinceColorMap,ProvinceColorMapSize,0);
            #ifdef TERRAIN_SHADER
                float political = step(0.82,province.a);
            #else
                float political = 1.0;
            #endif
            float knownLand = (1.0-ti)*land*boundaryBlend;
            // Owner colour transitions are sampled at the same ray geography
            // as the fill. Derivatives create a restrained pixel-width outline
            // without a separately projected native border ribbon.
            // Remove unknown owner values before derivative quads can carry
            // them into a neighbouring known pixel's outline.
            float3 knownOwner=province.rgb*(1.0-ti);
            float3 ownerGradient=abs(ddx(knownOwner))+abs(ddy(knownOwner));
            float ownerEdge=smoothstep(0.015,0.10,max(ownerGradient.x,max(ownerGradient.y,ownerGradient.z)));
            color = lerp(color, CaesarPoliticalColor(color, province.rgb, ownerEdge) * 1.32f, political * knownLand);
            float4 region = GetProvinceColor(mapUV, IndirectionMap, ProvinceColorMap, ProvinceColorMapSize, 1);
            float stripe = tex2D(OccupationMask, flat.xz / 11.0f).a;
            color = lerp(color, region.rgb, saturate(stripe * region.a) * knownLand);
            float regionMix = saturate(region.a)*(1.0-ti)*(1.0-land)*(1.0-frozen)*boundaryBlend*AG_Amount();
            color = lerp(color,region.rgb,regionMix*0.05f);
            // Province/sea-zone detail is also a material contour. Fade only
            // this fine detail at long range; country colour edges persist.
            float2 provinceID=tex2D(IndirectionMap,mapUV).xy;
            float2 idGradient=abs(ddx(provinceID))+abs(ddy(provinceID));
            float provinceEdge=smoothstep(0.35f/255.0f,1.10f/255.0f,max(idGradient.x,idGradient.y));
            float fineFade=1.0-smoothstep(0.20,0.80,AG_Amount());
            float knownSurface=(1.0-ti)*boundaryBlend;
            materialContour*=1.0-provinceEdge*fineFade*knownSurface*lerp(0.07,0.12,land);
            cloudStrength = 1.0-political*0.48*knownLand;
        #endif
        // Blend the two materials first, then draw their shared geographic
        // contours. Native RGB must not erase borders during its handoff.
        float nativeLand=nativeWeight*(1.0f-ti)*land*boundaryBlend;
        color=lerp(color,nativeRGB,nativeLand);
        color*=materialContour;
        float3 mapNormal = normalize(tex2D(HeightNormal,normalUV).rbg-0.5);
        float terrainRelief = 0.80+0.28*saturate(dot(mapNormal,normalize(float3(-0.5,0.85,0.3))));
        relief = lerp(1.0,terrainRelief,land*boundaryBlend*(1.0-smoothstep(0.20,0.75,AG_Amount())));
        visibility = lerp(GetFoW(flat,fow,FoWDiffuse),1.0,ti*AG_SHOW_UNEXPLORED_GEOGRAPHY);
        visibility = lerp(1.0,visibility,boundaryBlend*AG_Amount());
        visibility=lerp(visibility,1.0,smoothstep(0.20,0.75,AG_Amount()));
        relief=lerp(relief,1.0f,nativeLand);
    }
    // The coastline comes from the exact land sample used above, including
    // its antialias fraction. It cannot drift away from the terrain on zoom.
    float coastWidth=max(fwidth(actualLand),0.04);
    float coastBand=1.0-smoothstep(0.10,0.75,abs(actualLand-0.5)/coastWidth);
    // The land alpha already antialiases the shore. A second pale
    // contour exaggerates small RGB/land-mask differences during zoom.
    // Keep one shoreline only.
    float3 sun=AG_SunDirection();
    float4 weather=AG_Weather(AG_CloudPosition(flat,normal),normal,hit,sun,TerrainColorTint);
    weather.x*=cloudStrength;weather.z*=cloudStrength;
    // Same geographic solar response as native close terrain at the handoff.
    float bridge=1.0f-smoothstep(0.55f,0.92f,AG_Amount());
    float geographicDay=AG_GeographicDaylight(AG_SamplingPosition(flat,normal));
    weather.w=lerp(weather.w,geographicDay,bridge);
    weather.y=lerp(weather.y,geographicDay,bridge);
    color=AG_SurfaceWithWeather(color,normal,hit,relief,weather,sun);
    float3 view=AG_SafeNormalize(vCamPos-hit);
    float waterMask=(1.0-land)*(1.0-frozen)*(1.0-weather.x);
    if (waterMask>0.0f) color+=AG_RefinedOceanReflectionDay(flat,normal,view,sun,weather.w)*waterMask*AG_OrbitalAppearanceAmount();
    color *= visibility;
    if (AG_SHOW_UNEXPLORED_GEOGRAPHY < 0.5)
        color = lerp(color,AG_UnknownWithSun(flat,normal,hit,TerrainColorTint,sun),ti);
    return float4(saturate(color),1.0);
}

// Retain the material helper entry for authoring tools without changing the
// engine's vertex or sampler interfaces.
float4 AG_SurfacePixel(float3 flat,float3 normal,float3 hit)
{
    return AG_SurfacePixel(flat,normal,hit,float3(0,0,0),0.0f);
}

#endif

]]

## Vertex Shaders

VertexShader = 
{
	MainCode VertexShader
	[[
		VS_OUTPUT_TERRAIN main( const VS_INPUT_TERRAIN_NOTEXTURE VertexIn )
		{
			VS_OUTPUT_TERRAIN VertexOut;
			
		#ifdef USE_VERTEX_TEXTURE 
			float2 mapPos = VertexIn.position.xy * QuadOffset_Scale_IsDetail.z + QuadOffset_Scale_IsDetail.xy;
			float heightScale = vBorderLookup_HeightScale_UseMultisample_SeasonLerp.y * 255.0;

			VertexOut.uv = float2( ( mapPos.x + 0.5f ) / MAP_SIZE_X,  ( mapPos.y + 0.5f ) / MAP_SIZE_Y );
			VertexOut.uv2.x = ( mapPos.x + 0.5f ) / MAP_SIZE_X;
			VertexOut.uv2.y = ( mapPos.y + 0.5f - MAP_SIZE_Y ) / -MAP_SIZE_Y;
			VertexOut.uv2.xy *= float2( MAP_POW2_X, MAP_POW2_Y ); //POW2

			float2 heightMapUV = VertexOut.uv;
			heightMapUV.y = 1.0 - heightMapUV.y;

		#ifdef PDX_OPENGL
			float vHeight = tex2D( HeightMap, heightMapUV ).x * heightScale;
		#else
			float vHeight = tex2Dlod0( HeightMap, heightMapUV ).x * heightScale;
		#endif // PDX_OPENGL

			VertexOut.prepos = float3( mapPos.x, vHeight, mapPos.y );
			VertexOut.position = mul( ViewProjectionMatrix, float4( VertexOut.prepos, 1.0f ) );
		#else // !USE_VERTEX_TEXTURE
			float2 pos = VertexIn.position.xy * QuadOffset_Scale_IsDetail.z + QuadOffset_Scale_IsDetail.xy;
			float vSatPosZ = saturate( VertexIn.position.z ); // VertexIn.position.z can have a value [0-4], if != 0 then we shall displace vertex
			float vUseAltHeight = vSatPosZ * vSnap[ int( VertexIn.position.z - 1.0f ) ]; // the snap values are set to either 0 or 1 before each draw call to enable/disable snapping due to LOD
			pos += vUseAltHeight
				* float2( 1.0f - VertexIn.position.w, VertexIn.position.w ) // VertexIn.position.w determines offset direction
				* QuadOffset_Scale_IsDetail.z; // and of course we need to scale it to the same LOD

			VertexOut.uv = float2( ( pos.x + 0.5f ) / MAP_SIZE_X,  ( pos.y + 0.5f ) / MAP_SIZE_Y );
			VertexOut.uv2.x = ( pos.x + 0.5f ) / MAP_SIZE_X;
			VertexOut.uv2.y = ( pos.y + 0.5f - MAP_SIZE_Y ) / -MAP_SIZE_Y;	
			VertexOut.uv2.xy *= float2( MAP_POW2_X, MAP_POW2_Y ); //POW2

			float vHeight = VertexIn.height.x * vUseAltHeight - VertexIn.height.x;
			vHeight = VertexIn.height.y * vUseAltHeight - vHeight;

			vHeight *= 0.01f;
			VertexOut.prepos = float3( pos.x, vHeight, pos.y );
			VertexOut.position = mul( ViewProjectionMatrix, float4( VertexOut.prepos, 1.0f ) );
		#endif // USE_VERTEX_TEXTURE

            VertexOut.agCarrier = AG_Carrier(VertexOut.prepos, 17.0);
            // Deflate native relief before changing the carrier geometry.
            float3 agFlat = AG_FlatMapPosition(VertexOut.prepos);
            VertexOut.position = mul(ViewProjectionMatrix, float4(agFlat, 1.0));
            if (AG_UseGlobeProjection())
                VertexOut.position = mul(ViewProjectionMatrix, float4(VertexOut.agCarrier, 1.0));
			VertexOut.vShadowProj = mul( ShadowMapTextureMatrix, float4( VertexOut.prepos, 1.0f ) );

			// Output the screen-space texture coordinates
			float fHalfW = VertexOut.position.w * 0.5;
			VertexOut.vScreenCoord.x = ( VertexOut.position.x * 0.5 + fHalfW );
			VertexOut.vScreenCoord.y = ( fHalfW - VertexOut.position.y * 0.5 );
		#ifdef PDX_OPENGL
			VertexOut.vScreenCoord.y = -VertexOut.vScreenCoord.y;
		#endif
			VertexOut.vScreenCoord.z = VertexOut.position.w;
			VertexOut.vScreenCoord.w = VertexOut.position.w;

			return VertexOut;
		}
	]]
}

## Pixel Shaders

PixelShader = 
{
	MainCode PixelShaderUnderwater
	[[
		float4 main( VS_OUTPUT_TERRAIN Input ) : PDX_COLOR
		{
            clip(AG_UseGlobeProjection() ? -1.0 : 1.0);
			clip( WATER_HEIGHT - Input.prepos.y + TERRAIN_WATER_CLIP_HEIGHT );
			float latitude = AG_ChartLatitude(Input.prepos.z);
            float2 uv = float2(frac(Input.prepos.x / MAP_SIZE_X), 0.75f - latitude / (2.0f * AG_PI));
            float4 bed = AG_StorageSample(TerrainColorTint, uv);
            float relief = saturate(tex2D(HeightNormal, Input.uv2).b);
            return float4(bed.rgb * (0.93f + 0.07f * relief), 1.0f);
		}
	]]

	MainCode PixelShaderTerrain
	[[
		float3 ApplyMonsoon( float3 vColor, float3 vPos, inout float3 vNormal, float3 vMudNormal, float4 vFoWColor, float TerrainDiffuseAlpha, float3 vMonsoonDiffuse )
		{
			float vFade = saturate( vPos.y - 18.0f );
			float vNormalFade = saturate( saturate( vNormal.y + 0.9f ) * 10.0f );

			float vNoise = tex2D( FoWDiffuse, ( vPos.xz + 0.5f ) / 100.0f  ).r;
			float FoWDiffuseColor = tex2D( FoWDiffuse, ( vPos.xz + 0.5f ) / 10.0f  ).r;
			
			float vIsMonsoon = lerp( vFoWColor.b, vFoWColor.g, vFoWOpacity_Time.z ) * 0.70;

			vNoise += saturate( vPos.y - 220.0f )*( saturate( (vNormal.y-0.9f) * 1000.0f )*vIsMonsoon );
			vNoise = saturate( vNoise );

			float vHeavy = saturate( saturate( vNoise - ( 1.0f - vIsMonsoon ) ) * 5.0f );
			float vLight = saturate( ( saturate( vNoise + 0.5f ) - ( 1.0f - vIsMonsoon ) ) * 1.4f );

			float vHeightFade = 1.0f - saturate( vPos.y - 24.0f );
			
			float3 vMonsoonColor = vMonsoonDiffuse * ( 0.9f + 0.1f * FoWDiffuseColor);
			float vMonsoonStrength = saturate( vHeavy + vLight ) * vFade * vNormalFade * ( saturate( vIsMonsoon * 2.25f ) ) * vHeightFade * 0.8;
			vColor = lerp( vColor, vMonsoonColor, vMonsoonStrength );
			vNormal = lerp( vNormal, vMudNormal, saturate( vMonsoonStrength * 2.0 ) );
			return vColor;
		}

		float4 AG_NativeTerrain( VS_OUTPUT_TERRAIN Input )
		{
		#ifndef MAP_IGNORE_CLIP_HEIGHT
			// Curved appearance uses the atlas land mask instead of discarding
            // pixels belonging to its ocean/polar surface.
            clip( Input.prepos.y + TERRAIN_WATER_CLIP_HEIGHT - WATER_HEIGHT );
		#endif	
            // Fetch TI colour only at its return sites; do not retain it
            // through terrain/snow evaluation. Sample monsoon data at use too.
            float4 vFoWColor=GetFoWColor(Input.prepos,FoWTexture);
            float fTI=GetTI(vFoWColor);
            if ((fTI-0.99f)*1000.0f>0.0f)
                return float4(GetTIColor(Input.prepos,TITexture).rgb,1.0f);

			float2 vOffsets = float2( -0.5f / MAP_SIZE_X, -0.5f / MAP_SIZE_Y );
			
			float vAllSame;
			float4 IndexU, IndexV;
			calculate_index( tex2D( TerrainIDMap, Input.uv + vOffsets.xy ), IndexU, IndexV, vAllSame );
            #ifdef TERRAIN_AND_COLOR_SHADER
                // Political/terrain overlay keeps one native tile sample.
                // The full cross-tile normal blend is retained in terrain mode.
                vAllSame=1.0f;
            #endif

			float2 vTileRepeat = Input.uv2 * TERRAIN_TILE_FREQ * ( MAP_SIZE_Y / 2048.0f );
			vTileRepeat.x *= MAP_SIZE_X/MAP_SIZE_Y;
			
			float lod = clamp( trunc( mipmapLevel( vTileRepeat ) - 0.5f ), 0.0f, 6.0f );
			float vMipTexels = pow( 2.0f, ATLAS_TEXEL_POW2_EXPONENT - lod );
			float3 vHeightNormalSample = normalize( tex2D( HeightNormal, Input.uv2 ).rbg - 0.5f );
			
			float4 vTerrainSamplePosition = sample_terrain( IndexU.w, IndexV.w, vTileRepeat, vMipTexels, lod, NUM_TILES );
			float4 vTerrainDiffuseSample = tex2Dlod( TerrainDiffuse, vTerrainSamplePosition );

			float4 vMudSamplePosition = sample_terrain( IndexU.w, IndexV.w, vTileRepeat, vMipTexels, lod, 1.0f );
			float4 vMudDiffuseSample = tex2Dlod( MudDiffuse, vMudSamplePosition );
			float4 vMudNormalSamplePosition = sample_terrain( 2.0f, 3.0f, vTileRepeat, vMipTexels, lod, NUM_TILES);

	#ifdef TERRAIN_SHADER
		#ifdef NO_SHADER_TEXTURE_LOD
			float3 vTerrainNormalSample = float3( 0, 1, 0 );
			float3 vMudNormalSample = vTerrainNormalSample;
		#else
			float3 vTerrainNormalSample = tex2Dlod( TerrainNormal, vTerrainSamplePosition ).rbg - 0.5f;
			float3 vMudNormalSample = tex2Dlod( TerrainNormal, vMudNormalSamplePosition ).rgb - 0.5f;
		#endif //NO_SHADER_TEXTURE_LOD
	#endif

			
			if ( vAllSame < 1.0f && vBorderLookup_HeightScale_UseMultisample_SeasonLerp.z < 8.0f )
			{
				float4 TerrainSampleX = sample_terrain( IndexU.x, IndexV.x, vTileRepeat, vMipTexels, lod, NUM_TILES );
				float4 TerrainSampleY = sample_terrain( IndexU.y, IndexV.y, vTileRepeat, vMipTexels, lod, NUM_TILES );
				float4 TerrainSampleZ = sample_terrain( IndexU.z, IndexV.z, vTileRepeat, vMipTexels, lod, NUM_TILES );
				float4 ColorRD = tex2Dlod( TerrainDiffuse, TerrainSampleX );
				float4 ColorLU = tex2Dlod( TerrainDiffuse, TerrainSampleY );
				float4 ColorRU = tex2Dlod( TerrainDiffuse, TerrainSampleZ );

				float2 vFracVector = float2( Input.uv.x * MAP_SIZE_X - 0.5f, Input.uv.y * MAP_SIZE_Y - 0.5f );
				float2 vFrac = frac( vFracVector );

				const float vAlphaFactor = 10.0f;
				float4 vTestFrac = float4( vFrac.x, 1.0f - vFrac.x, vFrac.x, 1.0f - vFrac.x );
				float4 vTestRemainder = float4(
					1.0f + ColorLU.a * vAlphaFactor,
					1.0f + ColorRU.a * vAlphaFactor,
					1.0f + vTerrainDiffuseSample.a * vAlphaFactor,
					1.0f + ColorRD.a * vAlphaFactor );
				float4 vTest = vTestFrac * vTestRemainder;
				float2 yWeights = float2( ( vTest.x + vTest.y ) * vFrac.y, ( vTest.z + vTest.w ) * ( 1.0f - vFrac.y ) );
				float3 vBlendFactors = float3( vTest.x / ( vTest.x + vTest.y ),
					vTest.z / ( vTest.z + vTest.w ),
					yWeights.x / ( yWeights.x + yWeights.y ) );
				vTerrainDiffuseSample = lerp(
					lerp( ColorRU, ColorLU, vBlendFactors.x ),
					lerp( ColorRD, vTerrainDiffuseSample, vBlendFactors.y ),
					vBlendFactors.z );

		#ifdef TERRAIN_SHADER
			#ifndef NO_SHADER_TEXTURE_LOD
				float3 terrain_normalRD = tex2Dlod( TerrainNormal, TerrainSampleX ).rbg - 0.5f;
				float3 terrain_normalLU = tex2Dlod( TerrainNormal, TerrainSampleY ).rbg - 0.5f;
				float3 terrain_normalRU = tex2Dlod( TerrainNormal, TerrainSampleZ ).rbg - 0.5f;

				vTerrainNormalSample =
					( ( 1.0f - vBlendFactors.x ) * terrain_normalRU  + vBlendFactors.x * terrain_normalLU ) * ( 1.0f - vBlendFactors.z ) +
					( ( 1.0f - vBlendFactors.y ) * terrain_normalRD + vBlendFactors.y * vTerrainNormalSample ) * vBlendFactors.z;
			#endif
		#endif
			}

		#ifdef TERRAIN_AND_COLOR_SHADER
			float4 vColorMapSample = AG_GetProvinceColorSampled( Input.uv, IndirectionMap, ProvinceIndirectionMapSize,
															 ProvinceColorMap, ProvinceColorMapSize, 0 );
		#endif
			float3 TerrainColor = lerp( AG_StorageSample(TerrainColorTint, AG_UpperAtlasUV(Input.uv2) ), AG_StorageSample(TerrainColorTintSecond, AG_UpperAtlasUV(Input.uv2) ), vBorderLookup_HeightScale_UseMultisample_SeasonLerp.w ).rgb;
			float3 vOut;
	#ifdef TERRAIN_SHADER
		#ifdef TERRAIN_AND_COLOR_SHADER
			const float fTestThreshold = 0.82f;
			if( vColorMapSample.a < fTestThreshold )
		#endif
			{
				vFoWColor *= 0.55f;
                vHeightNormalSample = CalcNormalForLighting( vHeightNormalSample, vTerrainNormalSample );

				vTerrainDiffuseSample.rgb = GetOverlay( vTerrainDiffuseSample.rgb, TerrainColor, 0.75f );
				vTerrainDiffuseSample.rgb = ApplySnow( vTerrainDiffuseSample.rgb, Input.prepos, vHeightNormalSample, vFoWColor, FoWDiffuse );
				vTerrainDiffuseSample.rgb = ApplyMonsoon( vTerrainDiffuseSample.rgb, Input.prepos, vHeightNormalSample, vMudNormalSample, GetFoWColor(Input.prepos,MudTexture), vTerrainDiffuseSample.a, vMudDiffuseSample.rgb );
				vTerrainDiffuseSample.rgb = calculate_secondary_compressed( Input.uv, vTerrainDiffuseSample.rgb, Input.prepos.xz );

				vOut = CalculateMapLighting( vTerrainDiffuseSample.rgb, vHeightNormalSample ) * 1.6f;
			}
	#endif	// end TERRAIN_SHADER
	#ifdef COLOR_SHADER
		#ifdef TERRAIN_AND_COLOR_SHADER
			else
		#endif
			{
				vTerrainDiffuseSample.rgb = GetOverlay( vTerrainDiffuseSample.rgb, TerrainColor, 0.5f );

            #ifndef TERRAIN_AND_COLOR_SHADER
                float4 vColorMapSample=AG_GetProvinceColorSampled(Input.uv,IndirectionMap,
                    ProvinceIndirectionMapSize,ProvinceColorMap,ProvinceColorMapSize,0);
            #endif
                float3 gradient = abs(ddx(vColorMapSample.rgb)) + abs(ddy(vColorMapSample.rgb));
                float edge = smoothstep(0.015f, 0.10f, max(gradient.r, max(gradient.g, gradient.b)));
                vOut = CaesarPoliticalColor(vTerrainDiffuseSample.rgb, vColorMapSample.rgb, edge);
                vOut = CalculateMapLighting(vOut, vHeightNormalSample) * 1.32f;
				vOut = calculate_secondary( Input.uv, vOut, Input.prepos.xz ) * 1.32f;
			}
	#endif	// end COLOR_SHADER

            // Native materials are now called only by the actual native pass.
            float shadow=GetShadowScaled(SHADOW_WEIGHT_MAP,Input.vScreenCoord,ShadowMap);
            vOut*=shadow;
            vOut=ApplyDistanceFog(vOut,Input.prepos,vFoWColor,FoWDiffuse);
            return float4(lerp(ComposeSpecular(vOut,0.0f),
                GetTIColor(Input.prepos,TITexture).rgb,fTI),1);

		}

        float4 main( VS_OUTPUT_TERRAIN Input ) : PDX_COLOR
        {
            float agBlend=AG_MaterialAmount();
            bool projected=AG_UseGlobeProjection();
            float3 nativeRGB=float3(0,0,0);
            if (!projected && agBlend<1.0f)
                nativeRGB=AG_NativeTerrain(Input).rgb;
            float4 surface=float4(0,0,0,1);
            if (agBlend>0.0f)
            {
                float3 flat,normal,hit;
                float distanceToEarth=1.0e15f;
                if (AG_Ray(Input.agCarrier,flat,normal,hit))
                {
                    surface=AG_SurfacePixel(flat,normal,hit,nativeRGB,1.0f-agBlend);
                    float edge=AG_EarthPixelCoverage(Input.agCarrier);
                    if(edge<0.999f) surface.rgb=lerp(AG_Background(Input.agCarrier),surface.rgb,edge);
                    distanceToEarth=length(hit-vCamPos);
                }
                else surface=float4(AG_Background(Input.agCarrier),1);
                surface.rgb=AG_CompositeMoon(surface.rgb,Input.agCarrier,distanceToEarth);
                if (projected || agBlend>=1.0f) return surface;
            }
            nativeRGB=AG_NativeWeatherBridge(nativeRGB,Input.prepos);
            if (agBlend<=0.0f) return float4(nativeRGB,1);
            return float4(lerp(nativeRGB,surface.rgb,agBlend),1);

        }
	]]

	MainCode PixelShaderTerrainUnlit
	[[
		float4 main( VS_OUTPUT_TERRAIN Input ) : PDX_COLOR
		{
            if (AG_UseGlobeProjection()) return float4(1,1,1,1);
			// Grab the shadow term
			float fShadowTerm = CalculateShadow( Input.vShadowProj, ShadowMap );
			fShadowTerm = lerp(fShadowTerm, 1.0, AG_MaterialAmount());
            return float4( fShadowTerm, fShadowTerm, fShadowTerm, 1.0f );
		}
	]]
}


## Blend States

BlendState BlendState
{
	AlphaTest = no
	BlendEnable = no
	WriteMask = "RED|GREEN|BLUE|ALPHA"
}

## Rasterizer States

## Depth Stencil States

## Effects

Effect terrainunlit
{
	VertexShader = "VertexShader"
	PixelShader = "PixelShaderTerrainUnlit"
}

Effect terrain
{
	VertexShader = "VertexShader"
	PixelShader = "PixelShaderTerrain"
}

Effect underwater
{
	VertexShader = "VertexShader"
	PixelShader = "PixelShaderUnderwater"
}
