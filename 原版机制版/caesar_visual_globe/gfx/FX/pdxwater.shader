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
	"aether_weather.fxh"
	"aether_cube.fxh"
	"pdxmap.fxh"
	"shadow.fxh"
}


## Samplers

PixelShader = 
{
	Samplers = 
	{
		HeightTexture = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 0
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		WaterNormal = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 1
			MipFilter = "Linear"
			MinFilter = "Anisotropic"
		}

		ReflectionCubeMap = 
		{
			AddressV = "Mirror"
			MagFilter = "Linear"
			Type = "Cube"
			AddressU = "Mirror"
			Index = 2
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		WaterColor = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 3
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		WaterNoise = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 4
			MipFilter = "Linear"
			MinFilter = "Anisotropic"
		}

		WaterRefraction = 
		{
			AddressV = "Clamp"
			MagFilter = "Linear"
			AddressU = "Clamp"
			Index = 5
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		IceDiffuse = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 6
			MipFilter = "Linear"
			MinFilter = "Anisotropic"
		}

		IceNormal = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 7
			MipFilter = "Linear"
			MinFilter = "Anisotropic"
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

		ShadowMap = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 10
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		TITexture = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 11
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		ProvinceColorMap = 
		{
			AddressV = "Clamp"
			MagFilter = "Point"
			AddressU = "Clamp"
			Index = 12
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		IndirectionMap =
		{
			AddressV = "Clamp"
			MagFilter = "Point"
			AddressU = "Clamp"
			Index = 13
			MipFilter = "Linear"
			MinFilter = "Linear"
		}
	}
}


## Vertex Structs

VertexStruct VS_INPUT_WATER
{
    float2 position			: POSITION;
};


VertexStruct VS_OUTPUT_WATER
{
    float4 position			: PDX_POSITION;
	float3 pos				: TEXCOORD0; 
	float2 uv				: TEXCOORD1;
	float4 screen_pos		: TEXCOORD2; 
	float3 cubeRotation     : TEXCOORD3;
	float4 vShadowProj     : TEXCOORD4;	
	float4 vScreenCoord		: TEXCOORD5;
	float2 uv_ice			: TEXCOORD6;	
};

VertexStruct VS_INPUT_LAKE
{
    float4 position			: POSITION;
};

## Constant Buffers

ConstantBuffer( 2, 48 )
{
	float3 vTime_HalfPixelOffset;
}

## Shared Code

Code
[[
// SM3 D3DCompiler_43 can assign an illegal destination mask to inlined
// SINCOS here. Bounded 13th-order sine over [-pi,pi] has max error <2.2e-5.
float2 AG_WaterSinCos(float angle)
{
    float2 x=float2(angle,angle+AG_PI*0.5f);
    x=(frac(x/(2.0f*AG_PI)+0.5f)-0.5f)*(2.0f*AG_PI);
    float2 q=x*x;
    return x*(1.0f+q*(-1.0f/6.0f+q*(1.0f/120.0f+q*(-1.0f/5040.0f+
        q*(1.0f/362880.0f+q*(-1.0f/39916800.0f+q/6227020800.0f))))));
}

#ifdef PIXEL_SHADER
float4 CMG_WaterPigment(in sampler2D pigment, float2 uv)
{
    float2 tap = float2(1.8f,1.8f)/float2(2816.0f,1024.0f);
    float2 crossTap = float2(tap.x,-tap.y);
    float4 a = tex2Dlod(pigment,float4(uv+tap,0,1.30f));
    float4 b = tex2Dlod(pigment,float4(uv-tap,0,1.30f));
    float4 c = tex2Dlod(pigment,float4(uv+crossTap,0,1.30f));
    float4 d = tex2Dlod(pigment,float4(uv-crossTap,0,1.30f));
    float4 water = (a+b+c+d)*0.25f;
    // Cool slate offshore, a lighter and less saturated shelf at the coast.
    float depthTone = dot(water.rgb,float3(0.20f,0.68f,0.12f));
    water.rgb = lerp(water.rgb,depthTone.xxx,0.33f)*0.55f + float3(0.055f,0.100f,0.122f);
    water.rgb += (tex2D(FoWDiffuse,uv*float2(24.0f,9.0f)).r-0.5f)*0.025f;
    return water;
}
#endif

float3 AG_NativeSeaWeather(float3 color,float3 flat,in samplerCUBE packedCube)
{
    float3 sampling=AG_SamplingPosition(flat,float3(0,1,0));
    float day=AG_GeographicDaylight(sampling);
    color*=lerp(1.0f,AG_NIGHT_FLOOR+(1.0f-AG_NIGHT_FLOOR)*day,AG_MapLightAmount());
    float fade=AG_CloudZoomVisibility();
    if (fade<=0.0f) return color;
    float2 uv,unused;float weight,modulation;
    AG_CloudCoordinates(sampling,AG_AnimationTime(),uv,unused,weight,modulation);
    float lon=uv.x*(2.0f*AG_PI),lat=(0.25f-uv.y)*(2.0f*AG_PI);
    // Keep each sin/cos pair in XY; D3DCompiler_43 SM3 otherwise assigns
    // an invalid SINCOS destination mask when this helper is inlined.
    float2 longitudeSC=AG_WaterSinCos(lon);
    float2 latitudeSC=AG_WaterSinCos(lat);
    float3 direction=float3(latitudeSC.y*longitudeSC.y,latitudeSC.x,latitudeSC.y*longitudeSC.x);
    // Reuse the packed NASA cloud band already bound for water reflection.
    // Close native views magnify this image, so explicit mip0 is sufficient
    // and avoids derivatives inside TI/shoreline branches.
    float density=saturate(AG_SamplePackedCloudAtLod(packedCube,direction,0.0f)*modulation);
    float pole=1.0f-smoothstep(84.0f,89.5f,abs(lat)/AG_DEGREES);
    float cloud=density*AG_CLOUD_STRENGTH*fade*pole*lerp(0.58f,1.0f,AG_MaterialAmount());
    float3 cloudColor=lerp(float3(0.22f,0.25f,0.29f),float3(0.97f,0.97f,0.94f),lerp(1.0f,day,AG_MapLightAmount()));
    return lerp(color,cloudColor,cloud);
}
]]



## Vertex Shaders

VertexShader = 
{
	MainCode VertexShader
	[[
		VS_OUTPUT_WATER main( const VS_INPUT_WATER VertexIn )
		{
			VS_OUTPUT_WATER VertexOut;
			VertexOut.pos = float3( VertexIn.position.x, WATER_HEIGHT, VertexIn.position.y );
			VertexOut.position = mul( ViewProjectionMatrix, float4( VertexOut.pos.x, VertexOut.pos.y, VertexOut.pos.z, 1.0f ) );
			VertexOut.screen_pos = VertexOut.position;
			VertexOut.screen_pos.y = FLIP_SCREEN_POS( VertexOut.screen_pos.y );
			VertexOut.uv = float2( ( VertexIn.position.x + 0.5f ) / MAP_SIZE_X,  ( VertexIn.position.y + 0.5f - MAP_SIZE_Y ) / -MAP_SIZE_Y );
			VertexOut.uv *= float2( MAP_POW2_X, MAP_POW2_Y ); //POW2
			VertexOut.uv_ice = VertexOut.uv * float2( MAP_SIZE_X, MAP_SIZE_Y ) * 0.1f;
			VertexOut.uv_ice *= float2( FOW_POW2_X, FOW_POW2_Y ); //POW2
			float vAnimTime = vTime_HalfPixelOffset.x * 0.01f;
			VertexOut.cubeRotation = normalize( float3( sin( vAnimTime ) * 0.5f, sin( vAnimTime ), cos( vAnimTime ) * 0.3f ) );
			
			VertexOut.vShadowProj = mul( ShadowMapTextureMatrix, float4( VertexOut.pos, 1.0f ) );	
			
			// Output the screen-space texture coordinates
			VertexOut.vScreenCoord.x = ( VertexOut.position.x * 0.5 + VertexOut.position.w * 0.5 );
			VertexOut.vScreenCoord.y = ( VertexOut.position.w * 0.5 - VertexOut.position.y * 0.5 );
		#ifdef PDX_OPENGL
			VertexOut.vScreenCoord.y = -VertexOut.vScreenCoord.y;
		#endif			
			VertexOut.vScreenCoord.z = VertexOut.position.w;
			VertexOut.vScreenCoord.w = VertexOut.position.w;	
			
			return VertexOut;
		}
	]]
	
	MainCode VertexShaderLake
	[[
		VS_OUTPUT_WATER main( const VS_INPUT_LAKE VertexIn )
		{
			VS_OUTPUT_WATER VertexOut;
			VertexOut.pos = float3( VertexIn.position.x, VertexIn.position.z, VertexIn.position.y );
			VertexOut.position = mul( ViewProjectionMatrix, float4( VertexOut.pos.x, VertexOut.pos.y, VertexOut.pos.z, 1.0f ) );
			VertexOut.screen_pos = VertexOut.position;
			VertexOut.screen_pos.y = FLIP_SCREEN_POS( VertexOut.screen_pos.y );
			VertexOut.uv = float2( ( VertexIn.position.x + 0.5f ) / MAP_SIZE_X,  ( VertexIn.position.y + 0.5f - MAP_SIZE_Y ) / -MAP_SIZE_Y );
			VertexOut.uv *= float2( MAP_POW2_X, MAP_POW2_Y ); //POW2
			VertexOut.uv_ice = VertexOut.uv * float2( MAP_SIZE_X, MAP_SIZE_Y ) * 0.1f;
			VertexOut.uv_ice *= float2( FOW_POW2_X, FOW_POW2_Y ); //POW2
			float vAnimTime = vTime_HalfPixelOffset.x * 0.01f;
			VertexOut.cubeRotation = normalize( float3( sin( vAnimTime ) * 0.5f, sin( vAnimTime ), cos( vAnimTime ) * 0.3f ) );
			
			VertexOut.vShadowProj = mul( ShadowMapTextureMatrix, float4( VertexOut.pos, 1.0f ) );	
			
			// Output the screen-space texture coordinates
			VertexOut.vScreenCoord.x = ( VertexOut.position.x * 0.5 + VertexOut.position.w * 0.5 );
			VertexOut.vScreenCoord.y = ( VertexOut.position.w * 0.5 - VertexOut.position.y * 0.5 );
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
	MainCode PixelShader
	[[
		float3 CalcWaterNormal( float2 uv, float vTimeSpeed )
		{
			float vScaledTime = vTime_HalfPixelOffset.x * vTimeSpeed;
			uv *= float2( MAP_SIZE_X / 5632.0f, MAP_SIZE_Y / 2048.0f );
			float vScaleUV =5.0f; //25.0f - bigger numbers = smaller waves
			float2 time1 = vScaledTime * float2( 0.3f, 0.7f )*0.25f;
			float2 time2 = -vScaledTime * 0.25f * float2( 0.8f, 0.2f )*0.25f;
			float2 uv1 = vScaleUV * uv;
			float2 uv2 = vScaleUV * uv * 0.3; // 0.75
			float noiseScale = 12.0f; //5.0
			float3 noiseNormal1 = tex2D( WaterNoise, uv1 * noiseScale + time1 * 1.0f ).rgb - 0.5f;
			float3 noiseNormal2 = tex2D( WaterNoise, uv2 * noiseScale + time2 * 1.0f ).rgb - 0.5f;
			float3 normalNoise = noiseNormal1 + noiseNormal2 + float3( 0.0f, 0.0f, 0.3f );
			return normalize( /*normalWaves +*/ normalNoise ).xzy;
		}

		float4 ApplyIce( float4 vColor, float2 vPos, inout float3 vNormal, float4 vFoWColor, float2 vIceUV, out float vIceFade )
		{
			float vSnow = saturate( GetSnow(vFoWColor) - 0.9f );  // 0.2f set to 0.9 to make ice less visible
			vIceFade = vSnow*8.0f;
			float vIceNoise = tex2D( FoWDiffuse, ( vPos + 0.5f ) / 64.0f  ).r;
			vIceFade *= vIceNoise;
			float vMapLimitFade = saturate( saturate( (vPos.y/MAP_SIZE_Y) - 0.74f )*800.0f );
			vIceFade *= vMapLimitFade;
			vIceFade = saturate( ( vIceFade-0.5f ) * 10.0f );
			//vNormal = lerp( vNormal, tex2D( IceNormal, vIceUV ).rgb, vIceFade );
			vNormal = normalize( lerp( vNormal, normalize( tex2D( IceNormal, vIceUV ).rbg - 0.5f ), vIceFade ) )*0.75f;  //	added *0.75f to make ice even less visible
			float4 vIceColor = tex2D( IceDiffuse, vIceUV );
			vColor = lerp( vColor, vIceColor, saturate(vIceFade) );
			return vColor;
		}

		float4 main( VS_OUTPUT_WATER Input ) : PDX_COLOR
		{
            clip(AG_UseGlobeProjection() ? -1.0 : 1.0);
		#ifdef MAP_IGNORE_HEIGHT
			float waterHeight = 0.0f;
		#else
			float waterHeight = tex2D( HeightTexture, Input.uv ).x;
		#endif
			
			waterHeight /= ( 93.7f / 255.0f );
			waterHeight = saturate( ( waterHeight - 0.995f ) * 50.0f );

			float4 vFoWColor = GetFoWColor( Input.pos, FoWTexture);	
			float TI = GetTI( vFoWColor );	
			float4 vTIColor = GetTIColor( Input.pos, TITexture );
			float3 normal = CalcWaterNormal( Input.uv * WATER_TILE, vTimeScale * WATER_TIME_SCALE );
			float3 vEyeDir = normalize( Input.pos - vCamPos.xyz );
			float3 lodReflection = reflect( vEyeDir, normal );
		#ifdef PDX_OPENGLES
			lodReflection.y *= -1.0f;
		#endif
			// Evaluate derivatives before the per-pixel TI return; ice may still
			// change the final reflection direction, so this is a smooth-footprint LOD.
			float reflectionLod = AG_CubeBandLod( lodReflection, 1024.0f, 10.0f );

			float2 waterUV = Input.uv / float2(MAP_POW2_X, MAP_POW2_Y);
            if( ( TI - 0.99f ) * 1000.0f > 0.0f )
			{
				return float4(AG_NativeSeaWeather(lerp(vTIColor.rgb,CMG_WaterPigment(WaterColor,waterUV).rgb,AG_MaterialAmount()),Input.pos,ReflectionCubeMap),(1.0f-waterHeight)*(1.0f-AG_MaterialAmount()));
			}

			//Ice effect
			float4 waterColor = CMG_WaterPigment(WaterColor,waterUV);
            
			
			// Region colors (provinces)
			float2 flippedUV = waterUV;
			flippedUV.y = 1.0f - flippedUV.y;
			float4 vSample = GetProvinceColorSampled( flippedUV, IndirectionMap, ProvinceIndirectionMapSize,
													ProvinceColorMap, ProvinceColorMapSize, 1 );
			waterColor.rgb = lerp( waterColor.rgb, vSample.rgb, saturate( vSample.a * 0.05f ) );

			float vIceFade = 0.0f;
			waterColor = ApplyIce( waterColor, Input.pos.xz, normal, vFoWColor, Input.uv_ice, vIceFade );
			
			float3 reflection = reflect( vEyeDir, normal );

		#ifdef PDX_OPENGLES
			reflection.y *= -1.0f;
		#endif 

			float3 reflectiveColor = AG_SamplePackedReflectionAtLod( ReflectionCubeMap, reflection, reflectionLod ).rgb;

		#ifdef PDX_OPENGLES
			float3 refractiveColor = float3(0.1, 0.3, 0.5);
			float vRefractionScale = saturate( 5.0f - ( Input.screen_pos.z / Input.screen_pos.w ) * 5.0f );
		#else
			float2 refractiveUV = ( Input.screen_pos.xy / Input.screen_pos.w ) * 0.5f + 0.5f;
			refractiveUV.y = 1.0f - refractiveUV.y;
			refractiveUV += vTime_HalfPixelOffset.gb;
			float vRefractionScale = saturate( 5.0f - ( Input.screen_pos.z / Input.screen_pos.w ) * 5.0f );
			float3 refractiveColor = tex2D( WaterRefraction, (refractiveUV.xy - normal.xz * vRefractionScale * 0.15f) ).rgb;
		#endif

			float grazing = 1.0f - saturate(dot(-vEyeDir, normalize(normal)));
            float fresnel = (0.035f + 0.12f * grazing * grazing) * (1.0f - vIceFade);
            float3 H = normalize( -vLightDir + -vEyeDir );
			float vSpecWidth = MAP_SIZE_X*0.9f;
			
			float vSpecMultiplier = 0.10f;
			float specular = saturate( pow( saturate( dot( H, normal ) ), vSpecWidth ) * vSpecMultiplier );
			
			float3 base = lerp(waterColor.rgb, refractiveColor, 0.035f * (1.0f - vIceFade));
            float3 outColor = lerp(base, reflectiveColor, fresnel);
            float vFoW = GetFoW( Input.pos, vFoWColor, FoWDiffuse );
	
			// Grab the shadow term
			float4 vShadowCoord = Input.vScreenCoord;
			vShadowCoord.xz = vShadowCoord.xz + normal.xz * vRefractionScale * 0.06f;
			float fShadowTerm = GetShadowScaled( SHADOW_WEIGHT_WATER, vShadowCoord, ShadowMap );
			outColor *= fShadowTerm;	

			outColor = ApplyDistanceFog( outColor, Input.pos ) * vFoW;
			return float4(AG_NativeSeaWeather(lerp(lerp(ComposeSpecular(outColor,specular*vFoW),vTIColor.rgb,TI),waterColor.rgb,AG_MaterialAmount()),Input.pos,ReflectionCubeMap),(1.0f-waterHeight)*(1.0f-AG_MaterialAmount()));
		}
	]]
	
	MainCode PixelShaderLake
	[[
		float3 CalcWaterNormal( float2 uv, float vTimeSpeed )
		{
			float vScaledTime = vTime_HalfPixelOffset.x * vTimeSpeed;
			uv *= float2( MAP_SIZE_X / 5632.0f, MAP_SIZE_Y / 2048.0f );
			float vScaleUV =600.0f; //25.0f - bigger numbers = smaller waves
			float2 time1 = vScaledTime * float2( 0.3f, 0.7f );
			float2 time2 = -vScaledTime * 0.25f * float2( 0.8f, 0.2f );
			float2 uv1 = vScaleUV * uv;
			float2 uv2 = vScaleUV * uv * 0.3; // 0.75
			float noiseScale = 1.0f; //5.0
			float3 noiseNormal1 = tex2D( WaterNoise, uv1 * noiseScale + time1 * 1.0f ).rgb - 0.5f;
			float3 noiseNormal2 = tex2D( WaterNoise, uv2 * noiseScale + time2 * 1.0f ).rgb - 0.5f;
			float3 normalNoise = noiseNormal1 + noiseNormal2 + float3( 0.0f, 0.0f, 0.3f );
			return normalize( /*normalWaves +*/ normalNoise ).xzy;
		}

		float4 ApplyIce( float4 vColor, float2 vPos, inout float3 vNormal, float4 vFoWColor, float2 vIceUV, out float vIceFade )
		{
			float vSnow = saturate( GetSnow(vFoWColor) - 0.9f );  // 0.2f set to 0.9 to make ice less visible
			vIceFade = vSnow*8.0f;
			float vIceNoise = tex2D( FoWDiffuse, ( vPos + 0.5f ) / 64.0f  ).r;
			vIceFade *= vIceNoise;
			float vMapLimitFade = saturate( saturate( (vPos.y/MAP_SIZE_Y) - 0.74f )*800.0f );
			vIceFade *= vMapLimitFade;
			vIceFade = saturate( ( vIceFade-0.5f ) * 10.0f );
			//vNormal = lerp( vNormal, tex2D( IceNormal, vIceUV ).rgb, vIceFade );
			vNormal = normalize( lerp( vNormal, normalize( tex2D( IceNormal, vIceUV ).rbg - 0.5f ), vIceFade ) )*0.75f;  //	added *0.75f to make ice even less visible
			float4 vIceColor = tex2D( IceDiffuse, vIceUV );
			vColor = lerp( vColor, vIceColor, saturate(vIceFade) );
			return vColor;
		}

		float4 main( VS_OUTPUT_WATER Input ) : PDX_COLOR
		{
            clip(AG_UseGlobeProjection() ? -1.0 : 1.0);
			float waterHeight = Input.pos.y - ( tex2Dlod( HeightTexture, float4(Input.uv, 0.0, 0.0) ).x * 51.0 );
			waterHeight = ( 0.9f - waterHeight ) * 1.2f;
            clip(0.9999f - waterHeight);
			
			//if ( waterHeight > 0.99f )
			//	return float4( 0.0f, 1.0f, 0.0f, 1.0f );
			//else if ( waterHeight > 0.0f )
			//	return float4( 1.0f, 0.0f, 0.0f, 1.0f );
			//else
			//	return float4( 0.0f, 0.0f, 1.0f, 1.0f );
			
			//waterHeight = 0.5f - waterHeight;
			//waterHeight -= Input.pos.y;
			//waterHeight /= ( 93.7f / 255.0f );
			//waterHeight = saturate( ( waterHeight - 0.995f ) * 50.0f );

			float4 vFoWColor = GetFoWColor( Input.pos, FoWTexture);	
			float TI = GetTI( vFoWColor );	
			float4 vTIColor = GetTIColor( Input.pos, TITexture );
			float3 normal = CalcWaterNormal( Input.uv * WATER_TILE, vTimeScale * WATER_TIME_SCALE );
			float3 vEyeDir = normalize( Input.pos - vCamPos.xyz );
			float3 lodReflection = reflect( vEyeDir, normal );
		#ifdef PDX_OPENGLES
			lodReflection.y *= -1.0f;
		#endif
			float reflectionLod = AG_CubeBandLod( lodReflection, 1024.0f, 10.0f );

			float2 waterUV = Input.uv / float2(MAP_POW2_X, MAP_POW2_Y);
            if( ( TI - 0.99f ) * 1000.0f > 0.0f )
			{
				return float4(AG_NativeSeaWeather(lerp(vTIColor.rgb,CMG_WaterPigment(WaterColor,waterUV).rgb,AG_MaterialAmount()),Input.pos,ReflectionCubeMap),(1.0f-waterHeight)*(1.0f-AG_MaterialAmount()));
			}

			//Ice effect
			float4 waterColor = CMG_WaterPigment(WaterColor,waterUV);
            
			float vIceFade = 0.0f;
			waterColor = ApplyIce( waterColor, Input.pos.xz, normal, vFoWColor, Input.uv_ice, vIceFade );
			
			float3 reflection = reflect( vEyeDir, normal );

		#ifdef PDX_OPENGLES
			reflection.y *= -1.0f;
		#endif 
		
			float3 reflectiveColor = AG_SamplePackedReflectionAtLod( ReflectionCubeMap, reflection, reflectionLod ).rgb;

		#ifdef PDX_OPENGLES
			float3 refractiveColor = float3(0.1, 0.3, 0.5);
			float vRefractionScale = saturate( 5.0f - ( Input.screen_pos.z / Input.screen_pos.w ) * 5.0f );
		#else
			float2 refractiveUV = ( Input.screen_pos.xy / Input.screen_pos.w ) * 0.5f + 0.5f;
			refractiveUV.y = 1.0f - refractiveUV.y;
			refractiveUV += vTime_HalfPixelOffset.gb;
			float vRefractionScale = saturate( 5.0f - ( Input.screen_pos.z / Input.screen_pos.w ) * 5.0f );
			float3 refractiveColor = tex2D( WaterRefraction, (refractiveUV.xy - normal.xz * vRefractionScale * 0.15f) ).rgb;
		#endif

			float grazing = 1.0f - saturate(dot(-vEyeDir, normalize(normal)));
            float fresnel = (0.035f + 0.12f * grazing * grazing) * (1.0f - vIceFade);
            float3 H = normalize( -vLightDir + -vEyeDir );
			float vSpecWidth = MAP_SIZE_X*0.9f;
			
			float vSpecMultiplier = 0.10f;
			float specular = saturate( pow( saturate( dot( H, normal ) ), vSpecWidth ) * vSpecMultiplier );
			
			float3 base = lerp(waterColor.rgb, refractiveColor, 0.035f * (1.0f - vIceFade));
            float3 outColor = lerp(base, reflectiveColor, fresnel);
            float vFoW = GetFoW( Input.pos, vFoWColor, FoWDiffuse );

			// Grab the shadow term
			float4 vShadowCoord = Input.vScreenCoord;
			vShadowCoord.xz = vShadowCoord.xz + normal.xz * vRefractionScale * 0.06f;
			float fShadowTerm = GetShadowScaled( SHADOW_WEIGHT_WATER, vShadowCoord, ShadowMap );
			outColor *= fShadowTerm;	

			outColor = ApplyDistanceFog( outColor, Input.pos ) * vFoW;
			//return float4( waterHeight, 0.0f, 0.0f, 1.0f );
			return float4(AG_NativeSeaWeather(lerp(lerp(ComposeSpecular(outColor,specular*vFoW),vTIColor.rgb,TI),waterColor.rgb,AG_MaterialAmount()),Input.pos,ReflectionCubeMap),(1.0f-waterHeight)*(1.0f-AG_MaterialAmount()));
		}
	]]
	
	MainCode PixelShaderUnlit
	[[
		float4 main( VS_OUTPUT_WATER Input ) : PDX_COLOR
		{
            clip(AG_UseGlobeProjection() ? -1.0 : 1.0);
			// Grab the shadow term
			float fShadowTerm = CalculateShadow( Input.vShadowProj, ShadowMap);		
			return float4( fShadowTerm, fShadowTerm, fShadowTerm, 1.0f );
		}
	]]

}


## Blend States

BlendState BlendState
{
	AlphaTest = no
	WriteMask = "RED|GREEN|BLUE"
	SourceBlend = "src_alpha"
	BlendEnable = yes
	DestBlend = "inv_src_alpha"
}

## Rasterizer States

## Depth Stencil States

## Effects

Effect water
{
	VertexShader = "VertexShader"
	PixelShader = "PixelShader"
}

Effect waterunlit
{
	VertexShader = "VertexShader"
	PixelShader = "PixelShaderUnlit"
}

Effect PdxLake
{
	VertexShader = "VertexShaderLake"
	PixelShader = "PixelShaderLake"
}
