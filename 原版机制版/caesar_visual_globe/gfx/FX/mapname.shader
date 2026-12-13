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
    float3 vChartPos : TEXCOORD3;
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

    // Invert the visual chart on the lettering pass only. The original
    // vertex remains the authoritative position for fog and discovery.
    float2 CMG_NameShift(float2 xz)
    {
        float2 uv = float2(frac(xz.x/MAP_SIZE_X), saturate(1.0f - xz.y/MAP_SIZE_Y));
        float h = uv.y - 0.35f;
        float4 poly = float4(1.0f, h, h*h, h*h*h);
        float west = smoothstep(0.0f, 1.0f, (uv.x-0.003f-0.075f*uv.y)*11.0f)
                   * smoothstep(0.0f, 1.0f, (0.458f-uv.x)*12.0f);
    float2 base = float2(dot(poly, float4(31.1369175f, -144.4548578f, 130.3195068f, 12.3045993f)), dot(poly, float4(-285.4884656f, 329.6606038f, 1290.2980326f, -1194.3312463f)));
    float2 americas = float2(dot(poly, float4(-11.4585479f, 9.0501206f, -95.7346918f, 66.9892440f)), dot(poly, float4(-56.2939288f, -150.4330060f, -120.8447713f, 201.4319762f)));
    float2 shift = base + americas * west;
    {
        float4 du = (uv.x - float4(0.5905820f, 0.4914825f, 0.7419694f, 0.7535598f)) * float4(35.1082915f, 2.5921174f, 11.3865907f, 9.7781341f);
        float4 dv = (uv.y - float4(0.4871281f, 0.0033200f, 0.0823507f, 0.0533107f)) * float4(9.9987702f, 6.8029571f, 4.4101628f, 3.4647153f);
        float4 weight = exp2(-(du*du + dv*dv));
        shift += float2(dot(weight, float4(-20.3190430f, 62.2955514f, 182.1702874f, -249.2718309f)), dot(weight, float4(4.7106941f, -331.6945569f, -19.3560114f, -5.1411076f)));
    }
    {
        float4 du = (uv.x - float4(0.8225041f, 0.8610047f, 0.9428380f, 0.9678214f)) * float4(8.2245161f, 22.9023718f, 26.7136827f, 13.1675105f);
        float4 dv = (uv.y - float4(0.3919134f, 0.3007909f, 0.1603534f, 0.2645296f)) * float4(3.1958388f, 7.5301262f, 7.3212445f, 2.8266753f);
        float4 weight = exp2(-(du*du + dv*dv));
        shift += float2(dot(weight, float4(8.5401745f, -100.6391527f, 69.4957838f, -158.7573862f)), dot(weight, float4(-253.8674770f, -124.8095710f, 83.5288501f, -314.6005563f)));
    }
    {
        float4 du = (uv.x - float4(0.9149279f, 0.8190281f, 0.8517912f, 0.0754524f)) * float4(24.0951663f, 24.9396461f, 4.4527721f, 7.0108479f);
        float4 dv = (uv.y - float4(0.8969187f, 0.9030409f, 0.3689313f, 0.5054207f)) * float4(7.7843547f, 7.8062489f, 2.4833041f, 2.0005802f);
        float4 weight = exp2(-(du*du + dv*dv));
        shift += float2(dot(weight, float4(44.8271107f, -44.7187392f, 22.9362248f, 141.2900806f)), dot(weight, float4(-20.8976627f, -27.6436477f, 677.1384279f, 137.1896514f)));
    }
    {
        float4 du = (uv.x - float4(0.3480985f, 0.0076731f, 0.3914150f, 0.1493859f)) * float4(4.2276738f, 2.3943986f, 13.5314335f, 15.6618543f);
        float4 dv = (uv.y - float4(0.6921596f, 0.4214652f, 0.8762122f, 0.8645800f)) * float4(2.5229774f, 2.1856261f, 8.8030106f, 7.0970256f);
        float4 weight = exp2(-(du*du + dv*dv));
        shift += float2(dot(weight, float4(64.9144367f, -102.3711813f, -49.3331211f, 59.9911100f)), dot(weight, float4(-38.7420077f, 324.8775691f, 70.4886632f, 267.8019807f)));
    }
    {
        float4 du = (uv.x - float4(0.4529712f, 0.1130167f, 0.3906256f, 0.4247831f)) * float4(7.3444842f, 11.1034251f, 33.7629101f, 16.3263174f);
        float4 dv = (uv.y - float4(0.4544961f, -0.0007432f, 0.9859647f, 0.8684083f)) * float4(2.1704446f, 2.7957177f, 1.0843886f, 7.0967939f);
        float4 weight = exp2(-(du*du + dv*dv));
        shift += float2(dot(weight, float4(-24.4743782f, -169.5999645f, 13.2676965f, 22.7008761f)), dot(weight, float4(220.6310558f, -346.9786962f, 68.6706687f, -177.0183095f)));
    }
    {
        float4 du = (uv.x - float4(0.3582528f, 0.5596176f, 0.5941312f, 0.9967737f)) * float4(18.0975167f, 39.3358535f, 12.1748256f, 21.6999761f);
        float4 dv = (uv.y - float4(0.3756128f, 0.0032900f, 1.0043767f, 0.9478184f)) * float4(0.9754191f, 20.4631214f, 6.6981121f, 10.6464866f);
        float4 weight = exp2(-(du*du + dv*dv));
        shift += float2(dot(weight, float4(14.7490454f, 20.2823146f, 5.0555767f, -21.2520397f)), dot(weight, float4(-56.7954794f, -62.3730430f, 46.5005781f, -100.4705960f)));
    }
    {
        float4 du = (uv.x - float4(0.4440053f, 0.8738697f, 0.3955363f, 0.1339157f)) * float4(52.5273536f, 21.2031067f, 31.6259535f, 11.0793380f);
        float4 dv = (uv.y - float4(0.0558049f, 0.3042892f, 0.6260384f, 0.8269913f)) * float4(24.9468009f, 6.3914385f, 8.6015660f, 4.9941269f);
        float4 weight = exp2(-(du*du + dv*dv));
        shift += float2(dot(weight, float4(4.0324077f, 94.6750667f, -9.9144768f, -90.6713278f)), dot(weight, float4(-34.9603706f, 144.6913769f, -91.2456632f, -260.5025138f)));
    }
    {
        float4 du = (uv.x - float4(0.9787538f, 0.4879391f, 0.1298753f, -0.0069749f)) * float4(15.6533227f, 3.8073975f, 13.2592583f, 5.8683242f);
        float4 dv = (uv.y - float4(0.4006978f, -0.0077021f, 0.0589706f, 0.9589932f)) * float4(3.0319072f, 6.1670113f, 4.6736528f, 9.5836664f);
        float4 weight = exp2(-(du*du + dv*dv));
        shift += float2(dot(weight, float4(113.9650405f, -127.1994447f, 73.0008193f, -33.7866685f)), dot(weight, float4(198.3372320f, 264.5075678f, 254.8458253f, -129.3684371f)));
    }
        return shift;
    }

    float3 CMG_NamePosition(float3 original)
    {
        float a = AG_Amount();
        if (a <= 0.0f) return original;
        float2 localShift = CMG_NameShift(original.xz);
        float2 viewShift = CMG_NameShift(AG_Focus().xz);
        // Match both transitions in CMG_Chart. At full curvature the
        // longitude follows the camera, but latitude is geographic.
        float2 chartShift = lerp(localShift, viewShift, smoothstep(0.0f, 0.86f, a));
        chartShift.y *= 1.0f - smoothstep(0.35f, 1.0f, a);
        original.xz += localShift - chartShift;
        return original;
    }

    VS_OUTPUT main( const VS_INPUT v )
		{
			VS_OUTPUT Out;
			float4 vPos = float4( v.vPosition, 1.0f );
			vPos.xyz = CMG_NamePosition(vPos.xyz);
            Out.vChartPos = vPos.xyz;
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
		// Map fonts can store a translucent grey shadow in the same
        // texture as the dark strokes. Alpha alone turns both into ink.
        float CMG_NameMask(float4 glyph, float separation)
        {
            float grey = dot(glyph.rgb, float3(0.299f, 0.587f, 0.114f));
            float shadow = smoothstep(0.06f, 0.48f, grey);
            return glyph.a * (1.0f - 0.94f * separation * shadow);
        }

        float4 main( VS_OUTPUT v ) : PDX_COLOR
		{
			// Aether Globe: discard the far hemisphere and soften the visible limb.
			clip( v.vAGVisibility );
			float agRim = lerp( 1.0f, smoothstep( 0.0f, 0.16f, v.vAGVisibility ), AG_Amount() );
            // Keep name contrast on both hemispheres; retain a small far-view fade.
            agRim *= 1.0f-0.10f*smoothstep(0.55f,1.0f,AG_Amount());
            agRim *= AG_MoonOverlayVisibility(v.vChartPos);
            clip(agRim-0.000001f);
			float4 vSample = tex2D( DiffuseTexture, v.vTexCoord );
            // The day/night boundary moves through countries. Keep ink dark on
            // both sides. A fine warm keyline separates dark ink from deep
            // country colours, with stronger coverage on the globe.
            float globe = AG_MaterialAmount();
            float outline = lerp(0.55f,1.0f,globe);
            {
                // Measure UV per screen pixel in units of the 1024-wide stock
                // atlas. Dense CJK sheets use much smaller UVs per glyph.
                // Keep the original weight on the flat map and ease back to
                // it when small or foreshortened strokes merge with the shadow.
                float2 dx = ddx(v.vTexCoord);
                float2 dy = ddy(v.vTexCoord);
                float footprint = 1024.0f*sqrt(max(dot(dx,dx),dot(dy,dy)));
                float separation = globe*(1.0f-smoothstep(0.65f,1.60f,footprint));

                // Reuse the four outline taps as a rotated subpixel grid
                // for sharp strokes, including font sheets with no mipmaps.
                float2 du = lerp(dx*0.85f, dx*0.375f + dy*0.125f, separation);
                float2 dv = lerp(dy*0.85f, dy*0.375f - dx*0.125f, separation);
                float4 taps;
                taps.x = CMG_NameMask(tex2D(DiffuseTexture,v.vTexCoord+du),separation);
                taps.y = CMG_NameMask(tex2D(DiffuseTexture,v.vTexCoord-du),separation);
                taps.z = CMG_NameMask(tex2D(DiffuseTexture,v.vTexCoord+dv),separation);
                taps.w = CMG_NameMask(tex2D(DiffuseTexture,v.vTexCoord-dv),separation);
                float rim = max(max(taps.x,taps.y),max(taps.z,taps.w));
                float mask = CMG_NameMask(vSample,separation);
                mask = lerp(mask,dot(taps,float4(0.25f,0.25f,0.25f,0.25f)),0.8f*separation);
                float coverage = mask*(1.7f-0.7f*mask);
                float halo = rim*(1.0f-coverage)*0.57f;
                float opacity = coverage+halo;
                float3 ink = float3(0.048f,0.037f,0.032f);
                float3 paper = float3(0.85f,0.80f,0.70f);
                float3 outlined = (ink*coverage+paper*halo)/max(opacity,0.00001f);
                vSample = lerp(vSample,float4(outlined,opacity),outline);
            }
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
