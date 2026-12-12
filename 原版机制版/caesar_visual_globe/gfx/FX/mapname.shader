## Includes

Includes = {
	"constants.fxh"
	"standardfuncsgfx.fxh"
	"aether_globe.fxh"
	"aether_visual020.fxh"
	"aether_moon_scene.fxh"
	"aether_sun_scene.fxh"
	"aether_orbit.fxh"
}


## Samplers

PixelShader = 
{
	Samplers = 
	{
		DiffuseTexture = 
		{
			AddressV = "Clamp"
			MagFilter = "Linear"
			MipMapLodBias = -1
			AddressU = "Clamp"
			Index = 0
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		FoWTexture = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 1
			MipFilter = "Linear"
			MinFilter = "Linear"
		}

		FoWDiffuse = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
			Index = 2
			MipFilter = "Linear"
			MinFilter = "Linear"
		}


	}
}


## Vertex Structs


VertexStruct VS_INPUT
{
    float3 vPosition  : POSITION;
	float2 vTexCoord  : TEXCOORD0;
};


VertexStruct VS_OUTPUT
{
    float4 vPosition : PDX_POSITION;
	float3 vPrepos   : TEXCOORD0;
    float2 vTexCoord : TEXCOORD1;
	float vAGVisibility : TEXCOORD2;
};


## Constant Buffers

ConstantBuffer( 1, 32 )
{
	float2 vTargetOpacity_Fade;
}

## Shared Code

## Vertex Shaders

VertexShader = 
{
	MainCode VertexShader
	[[
		VS_OUTPUT main( const VS_INPUT v )
		{
			VS_OUTPUT Out;
			float4 vPos = float4( v.vPosition, 1.0f );
			Out.vAGVisibility = AG_Visibility( vPos.xyz );
			vPos.xyz = AG_Project( vPos.xyz );
			float4 vDistortedPos = vPos - float4( vCamLookAtDir * 0.5f, 0.0f );
			vPos = mul( ViewProjectionMatrix, vPos );
			
			// move z value slightly closer to camera to avoid intersections with terrain
			float vNewZ = dot( vDistortedPos, float4( GetMatrixData( ViewProjectionMatrix, 2, 0 ), GetMatrixData( ViewProjectionMatrix, 2, 1 ), GetMatrixData( ViewProjectionMatrix, 2, 2 ), GetMatrixData( ViewProjectionMatrix, 2, 3 ) ) );
			
			Out.vPosition = float4( vPos.xy, vNewZ, vPos.w );
			Out.vPrepos = v.vPosition.xyz;
			Out.vTexCoord = v.vTexCoord;
			return Out;
		}
	]]

}


## Pixel Shaders

PixelShader = 
{
	MainCode PixelShader
	[[
		float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			// Aether Globe: discard the far hemisphere and soften the visible limb.
			clip( v.vAGVisibility );
			float agRim = AG_DetailVisibility()*lerp( 1.0f, smoothstep( 0.0f, 0.16f, v.vAGVisibility ), AG_Amount() );
            // Keep name contrast on both hemispheres; retain a small far-view fade.
            agRim *= 1.0f-0.10f*smoothstep(0.55f,1.0f,AG_Amount());
            agRim *= AG_MoonOverlayVisibility(v.vPrepos);
            clip(agRim-0.000001f);
			float4 vSample = tex2D( DiffuseTexture, v.vTexCoord );
			vSample.a *= vTargetOpacity_Fade.x * vTargetOpacity_Fade.y * agRim;	
			// Native distance fog washes black glyphs toward gray as the camera recedes.
            // Blend only that fog away with the material handoff; retain FoW/TI.
            float4 agNameFoW=GetFoWColor(v.vPrepos,FoWTexture);
            float3 agNameFogged=ApplyDistanceFog(vSample.rgb,v.vPrepos);
            vSample.rgb=lerp(agNameFogged,vSample.rgb,AG_MaterialAmount())
                *GetFoW(v.vPrepos,agNameFoW,FoWDiffuse);
			// Geographic reveal must never reveal unknown country names.
			if( AG_Amount() > 0.0f )
			{
				float agTI = GetTI( GetFoWColor( v.vPrepos, FoWTexture ) );
				clip( 0.99f - agTI );
				vSample.a *= 1.0f - agTI;
			}
            float agNight=AG_OrbitalNightness(v.vPrepos);
            // Softer gray-white ink at night; preserve full daylight contrast.
            float3 nightInk=lerp(vSample.rgb,max(vSample.rgb,float3(0.68f,0.71f,0.74f)),0.80f);
            nightInk=min(nightInk,float3(0.78f,0.80f,0.82f));
            vSample.rgb=lerp(vSample.rgb,nightInk,agNight);
			return vSample;
			
		}
	]]

}


## Blend States

BlendState BlendState
{
	AlphaTest = no
	WriteMask = "RED|GREEN|BLUE"
	SourceBlend = "src_alpha"
	DestBlend = "inv_src_alpha"
	BlendEnable = yes
}

## Rasterizer States

## Depth Stencil States

## Effects

Effect mapname
{
	VertexShader = "VertexShader"
	PixelShader = "PixelShader"
}
