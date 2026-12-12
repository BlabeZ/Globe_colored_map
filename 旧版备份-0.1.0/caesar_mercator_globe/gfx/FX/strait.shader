## Includes

Includes = {
	"constants.fxh"
	"standardfuncsgfx.fxh"
	"aether_globe.fxh"
	"aether_visual020.fxh"
}


## Samplers

PixelShader = 
{
	Samplers = 
	{
		DiffuseTexture = 
		{
			AddressV = "Wrap"
			MagFilter = "Linear"
			AddressU = "Wrap"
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
    float4 vPosition		: POSITION;
    float4 vColor			: PDX_COLOR;
	float2 vUV				: TEXCOORD0;
};


VertexStruct VS_OUTPUT
{
    float4  vPosition 	: PDX_POSITION;
    float4  vColor		: PDX_COLOR;
    float2	vUV		  	: TEXCOORD0;
	float3	vPos		: TEXCOORD1;
	float vAGVisibility : TEXCOORD2;
};


## Constant Buffers



## Shared Code

## Vertex Shaders

VertexShader = 
{
	MainCode VertexShader
	[[
		VS_OUTPUT main( const VS_INPUT v )
		{
			VS_OUTPUT Out;
		   	
			float4 vPos = float4( v.vPosition.xyz, 1.0f );
			Out.vAGVisibility = AG_Visibility( vPos.xyz );
			vPos.xyz = AG_Project( vPos.xyz );
		   	Out.vPosition  = mul( ViewProjectionMatrix, vPos );
			// move z value slightly closer to camera to avoid intersections with terrain
			float4 vDistortedPos = vPos - float4( vCamLookAtDir * 0.05f, 0.0f );
			float vNewZ = dot( vDistortedPos, float4( GetMatrixData( ViewProjectionMatrix, 2, 0 ), GetMatrixData( ViewProjectionMatrix, 2, 1 ), GetMatrixData( ViewProjectionMatrix, 2, 2 ), GetMatrixData( ViewProjectionMatrix, 2, 3 ) ) );
			Out.vPosition.z = vNewZ;
			
		   	Out.vUV = v.vUV;
			Out.vPos = v.vPosition.xyz;

			Out.vColor = v.vColor;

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
			float agRim = lerp( 1.0f, smoothstep( 0.0f, 0.16f, v.vAGVisibility ), AG_Amount() );
            agRim *= AG_MapInformationVisibility();
            clip(agRim-0.000001f);
			float4 vFoWColor = GetFoWColor( v.vPos, FoWTexture);	
			float TI = GetTI( vFoWColor );
			clip( 0.99f - TI );
			float4 vColor = tex2D( DiffuseTexture, v.vUV )*0.8f; // transparency, added *0.8f

			vColor.rgb *= v.vColor.rgb*0.65f; // added *0.65f

			vColor.rgb = ApplyDistanceFog( vColor.rgb, v.vPos, vFoWColor, FoWDiffuse );	
			
			vColor.a *= agRim;
			if( AG_Amount() > 0.0f )
				vColor.a *= 1.0f - TI;
			return vColor;
		}
	]]

}


## Blend States

BlendState BlendState
{
	SourceBlend = "SRC_ALPHA"
	AlphaTest = no
	BlendEnable = yes
	DestBlend = "INV_SRC_ALPHA"
}

## Rasterizer States

RasterizerState RasterizerState
{
	FrontCCW = no
	CullMode = "CULL_BACK"
	FillMode = "FILL_SOLID"
}

## Depth Stencil States

DepthStencilState DepthStencil
{
	DepthEnable = yes
}

## Effects

Effect strait
{
	VertexShader = "VertexShader"
	PixelShader = "PixelShader"
}
