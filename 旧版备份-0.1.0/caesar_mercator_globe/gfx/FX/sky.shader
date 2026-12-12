## Includes

Includes = {
	"constants.fxh"
	"standardfuncsgfx.fxh"
	"aether_globe.fxh"
	"aether_visual020.fxh"
	"aether_atmosphere.fxh"
	"aether_space.fxh"
	"aether_materials.fxh"
	"aether_ocean.fxh"
	"aether_cube.fxh"
}


## Samplers

PixelShader =
{
	Samplers =
	{
		ReflectionCubeMap =
		{
			AddressV = "Mirror"
			MagFilter = "Linear"
			Type = "Cube"
			AddressU = "Mirror"
			Index = 0
			MipFilter = "Linear"
			MinFilter = "Linear"
		}
	}
}


## Vertex Structs

VertexStruct VS_INPUT_SKY
{
	float2 position			: POSITION;
};

VertexStruct VS_OUTPUT_SKY
{
	float4 position		: PDX_POSITION;
	float3 pos			: TEXCOORD0;
};


## Constant Buffers


## Shared Code


## Vertex Shaders

VertexShader =
{
	MainCode VertexShader
	[[
		VS_OUTPUT_SKY main( const VS_INPUT_SKY VertexIn )
		{
			VS_OUTPUT_SKY VertexOut;
			VertexOut.position = float4( VertexIn.position, 1.0f, 1.0f );
			float4 position = mul( InvViewProjMatrix, VertexOut.position );
			position.xyz /= position.w;
			VertexOut.pos = position.xyz;
			return VertexOut;
		}
	]]
}


## Pixel Shaders

PixelShader =
{
	MainCode PixelShader
	[[
        float3 AG_StaticBackground(float3 carrier)
        {
            return AG_AtmosphereBackground(float3(0.010f,0.017f,0.031f),carrier,AG_SunDirection());
        }
		float3 AG_GlobeFallback(float3 carrier, in samplerCUBE packedCube)
		{
			float3 flat;
			float3 normal;
			float3 hit;
			bool surfaceHit = AG_Ray(carrier,flat,normal,hit);
			if (!surfaceHit)
				return AG_StaticBackground(carrier);

			float3 samplingPosition = AG_SamplingPosition(flat,normal);
			float latitude = AG_SurfaceLatitude(samplingPosition);
			float longitude = frac(samplingPosition.x / MAP_SIZE_X) * (2.0f * AG_PI);
			float latitudeCosine = cos(latitude);
			float3 atlasDirection = float3(latitudeCosine*cos(longitude),sin(latitude),latitudeCosine*sin(longitude));
			float earthLod = AG_CubeBandLod(atlasDirection,1024.0f,8.0f);
			float4 earth = AG_SamplePackedEarthAtLod(packedCube,atlasDirection,earthLod);

			// Match AG_SurfacePixel's native-to-cap chart. Longitude comes from
			// physical U while latitude stays on the shared C1 terrain chart.
			float exteriorBlend = AG_ExteriorChartBlend(flat);
			float2 geography = AG_PhysicalGlobeCoordinates(normal);
			geography.y = latitude;
			float capLongitude = frac(geography.x) * (2.0f * AG_PI);
			float capLatitudeCosine = cos(geography.y);
			float3 capDirection = float3(capLatitudeCosine*cos(capLongitude),
				sin(geography.y),capLatitudeCosine*sin(capLongitude));
			if (exteriorBlend > 0.0f)
			{
				float4 cap = AG_SamplePackedEarthAtLod(packedCube,capDirection,earthLod);
				earth = lerp(earth,cap,exteriorBlend);
			}

			float3 cloudPosition = AG_CloudPosition(flat,normal);
			float cloudLatitude = AG_SurfaceLatitude(cloudPosition);
			float cloudLongitude = frac(cloudPosition.x / MAP_SIZE_X) * (2.0f * AG_PI);
			float cloudLatitudeCosine = cos(cloudLatitude);
			float3 cloudDirection = float3(cloudLatitudeCosine*cos(cloudLongitude),sin(cloudLatitude),cloudLatitudeCosine*sin(cloudLongitude));
			float cloudLod = AG_CubeBandLod(cloudDirection,1024.0f,8.0f);
			float cloudDensity = AG_SamplePackedCloudAtLod(packedCube,cloudDirection,cloudLod);
			// Clouds and ground share the same C1 latitude. Keep static cloud
			// density attached to physical U in the cap crossfade as well.
			float3 cloudCapDirection = float3(capLatitudeCosine*cos(capLongitude),
				sin(cloudLatitude),capLatitudeCosine*sin(capLongitude));
			if (exteriorBlend > 0.0f)
			{
				float cloudCap = AG_SamplePackedCloudAtLod(packedCube,cloudCapDirection,cloudLod);
				cloudDensity = lerp(cloudDensity,cloudCap,exteriorBlend);
			}

			float actualLand = saturate(earth.a);
			float frozen = smoothstep(0.25f,0.50f,earth.r)*(1.0f-actualLand)
				*smoothstep(65.0f,78.0f,abs(latitude)/AG_DEGREES);
			float reflectionMask = (1.0f-actualLand)*(1.0f-frozen);
			float3 albedo = earth.rgb;
			float surfaceLuma = dot(albedo,float3(0.2126f,0.7152f,0.0722f));
			albedo = lerp(float3(surfaceLuma,surfaceLuma,surfaceLuma),albedo,0.90f) * 0.92f;

			float poleFade = 1.0f-smoothstep(84.0f,89.5f,abs(cloudLatitude)/AG_DEGREES);
			float cloud = cloudDensity * poleFade * AG_CLOUD_STRENGTH
				* AG_CloudZoomVisibility() * AG_CloudCoverage(cloudPosition);
			float3 sun = AG_SunDirection();
			float3 color = AG_SurfaceWithSun(albedo,normal,hit,1.0f,cloud,sun);
			float3 view = normalize(vCamPos-hit);
            // The native sky has no ticking c22.y; keep the static fallback.
			float waterMask=reflectionMask*(1.0f-cloud);
            if (waterMask>0.0f) color+=AG_StaticOceanReflection(flat,normal,view,sun)*waterMask;
            float edge=AG_EarthPixelCoverage(carrier);
            if(edge<0.999f) color=lerp(AG_StaticBackground(carrier),color,edge);
            return saturate(color);
		}

		float4 main( VS_OUTPUT_SKY Input ) : PDX_COLOR
		{
			if (AG_UseGlobeProjection())
				return float4(AG_GlobeFallback(Input.pos, ReflectionCubeMap), 1.0f);

			float3 color = AG_SamplePackedReflection( ReflectionCubeMap, normalize( Input.pos - vCamPos ) ).rgb;
			float3 fog = ApplyDistanceFog( color.rgb, Input.pos );
			color = lerp( fog, color, saturate( Input.pos.y / 300.0f ) );
			return float4(lerp(ComposeSpecular(color,0.0f),AG_StaticBackground(Input.pos),AG_MaterialAmount()),1.0f);
		}
	]]
}


## Blend States

BlendState BlendState
{
	AlphaTest = no
	BlendEnable = no
	WriteMask = "RED|GREEN|BLUE"
}

## Rasterizer States

## Depth Stencil States

## Effects

Effect sky
{
	VertexShader = "VertexShader"
	PixelShader = "PixelShader"
}
