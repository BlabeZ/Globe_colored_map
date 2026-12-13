Includes = {
    "gui.fxh"
    "aether_sampling.fxh"
    "aether_moon_scene.fxh"
    "aether_space.fxh"
}

PixelShader = {
    Samplers = {
        MapTexture = {
            Index = 0
            MagFilter = "Linear"
            MinFilter = "Linear"
            MipFilter = "Linear"
            AddressU = "Wrap"
            AddressV = "Clamp"
        }
    }
}

VertexStruct VS_OUTPUT {
    float4 vPosition : PDX_POSITION;
    float2 vNdc : TEXCOORD0;
    float2 vOwnerNdc : TEXCOORD1;
    float2 vCorner : TEXCOORD2;
    float vPhase : TEXCOORD3;
};

VertexShader = {
    MainCode VertexShader
    [[
        VS_OUTPUT main(const VS_INPUT v)
        {
            VS_OUTPUT o;
            // A native 2816-frame sprite supplies a one-pixel-wide UV cell.
            // Expand its ordinary icon quad in the VS; the original geometry
            // is retained separately to follow the real menu panel's hide.
            float2 corner = float2(v.vTexCoord.x * 256.0f, v.vTexCoord.y);
            float4 owner = mul(WorldViewProjectionMatrix, float4(v.vPosition.xyz, 1.0f));
            o.vNdc = float2(corner.x * 2.0f - 1.0f, 1.0f - corner.y * 2.0f);
            o.vPosition = float4(o.vNdc, 0.0f, 1.0f);
            o.vOwnerNdc = owner.xy / max(abs(owner.w), 0.000001f);
            o.vCorner = corner;
            // Stock GUI shaders receive this atlas-frame offset in the VS.
            // Preserve the terminal frame of a non-looping sprite. Wrapping
            // Offset.x back to zero would restart the full-screen reveal.
            o.vPhase = saturate(Offset.x);
            // CENTER_UP is near x=0 in clip space, UPPER_LEFT near x=-1.
            if (o.vOwnerNdc.x > -0.5f)
            {
                // EU4 1.37.5 hands over at ~2.8 s. Match frame zero by
                // 2.5 s and retire the entire quad at 3.2 s (30 fps).
                if (o.vPhase >= 96.0f / 256.0f)
                    o.vPosition = float4(2, 2, 0, 1);
                o.vPhase = min(0.0f, o.vPhase * (256.0f / 75.0f) - 1.0f);
            }
            return o;
        }
    ]]
}

PixelShader = {
    MainCode PixelShader
    [[
        static const float AG_MENU_PI = 3.14159265358979323846f;
        static const float AG_MENU_RADIUS = 0.295f;
        static const float2 AG_MENU_CENTER = float2(0.50f, 0.43f);

        // The same centre drives the disc, globe and lunar terminator.
        static const float3 CMG_MENU_SUN = float3(-0.60f, 0.19f, 0.25f);

        float3 AG_MenuSun(float2 p)
        {
            // A fixed, distant warm-white star balances the Earth; the Moon
            // remains the only body following an orbit in the menu.
            float2 sunPosition = CMG_MENU_SUN.xy;
            float d = length(p - sunPosition);
            const float sunRadius=0.0056152445f;
            float q=d/sunRadius;
            float pixelSpan=abs(ddx(p.x))/sunRadius;
            if (q>2.15f) return float3(0,0,0);
            float disc=CMG_SunCoverage(q,pixelSpan);
            float mu = sqrt(saturate(1.0f - q*q));
            float outside=max(q-1.0f,0.0f);
            float2 coronaCoord=(p-sunPosition)/sunRadius;
            float filament=0.90f+0.10f*sin(dot(coronaCoord,float2(9.1f,4.7f)))
                *sin(dot(coronaCoord,float2(-5.3f,8.1f)));
            float innerCorona=0.20f*exp2(-outside*8.0f);
            float outerCorona=0.045f*exp2(-outside*3.2f)*filament;
            float coronaMask=(1.0f-smoothstep(1.65f,2.15f,q))*(1.0f-disc);
            float3 body = CMG_Photosphere(MapTexture,float3(coronaCoord,mu),pixelSpan,mu);
            float3 corona=lerp(float3(1.0f,0.93f,0.79f),float3(1.0f,0.72f,0.40f),saturate(outside))
                *(innerCorona+outerCorona)*coronaMask;
            return body * disc + 0.55f * corona;
        }

        float3 AG_MenuScene(float2 uv, float aspect, float phase)
        {
            float3 space=AG_StarfieldFast(normalize(float3((uv.x-0.5f)*aspect,0.5f-uv.y,1.0f)));
            float2 p = float2((uv.x - AG_MENU_CENTER.x) * aspect, AG_MENU_CENTER.y - uv.y);
            float radial = length(p);
            float2 sphereXY = p / AG_MENU_RADIUS;
            float r2 = dot(sphereXY, sphereXY);
            float z = sqrt(saturate(1.0f - r2));
            float3 n = normalize(float3(sphereXY, z));
            // The clock is the frame offset maintained by FrameAnimatedSprite,
            // not the non-ticking Time field of an ordinary GUI background.
            float longitude = atan2(n.x, n.z) + phase * (2.0f * AG_MENU_PI);
            float latitude = asin(clamp(n.y, -1.0f, 1.0f));
            float u = 0.5f + longitude / (2.0f * AG_MENU_PI);
            float sv = clamp(0.75f - latitude / (2.0f * AG_MENU_PI), 0.5005f, 0.9995f);
            float cv = clamp(0.25f - latitude / (2.0f * AG_MENU_PI), 0.0005f, 0.4995f);
            float4 surface=AG_FilteredAtlas(MapTexture,float2(u,sv),1.0f);
            float3 albedo=surface.rgb;
            float cloud = saturate((AG_FilteredAtlas(MapTexture,float2(u,cv),0.0f).a - 0.08f) * 0.38f);
            float3 sun = normalize(CMG_MENU_SUN);
            float ndl=dot(n,sun);
            float day=smoothstep(-0.10f,0.16f,ndl);
            float diffuse=pow(saturate(ndl),0.90f);
            float limb = pow(saturate(1.0f - z), 1.45f);
            float3 ground = albedo * (0.39f + 0.82f * diffuse);
            ground = lerp(ground, lerp(float3(0.20f, 0.23f, 0.28f),
                float3(0.90f, 0.93f, 0.97f), diffuse), cloud);
            float glint=pow(saturate(dot(n,normalize(sun+float3(0,0,1)))),110.0f);
            float shoulder=pow(saturate(dot(n,normalize(sun+float3(0,0,1)))),42.0f);
            ground+=float3(0.25f,0.24f,0.215f)*(glint+shoulder*0.10f)
                *(1.0f-surface.a)*(1.0f-cloud);
            ground += float3(0.025f, 0.080f, 0.135f) * (0.22f + 0.78f * day) * limb;
            ground*=0.86f+0.14f*z;
            float ratio = radial / AG_MENU_RADIUS;
            float mask=saturate(0.5f+(1.0f-ratio)/max(fwidth(ratio),0.000001f));
            float halo = exp2(-max(ratio - 1.0f, 0.0f) * 44.72f)
                * saturate((ratio - 0.91f) * 7.5f);
            float3 atmosphere = float3(0.035f, 0.24f, 0.48f) * halo * 0.52f;
            float3 color = lerp(space + AG_MenuSun(p), ground, mask) + atmosphere;

            // Reuse the textured lunar body and compressed orbit.
            // Orthographic menu rays share an explicit Earth depth, so the
            // Moon can pass behind Earth and across its foreground correctly.
            float earthDistance = r2 <= 1.0f ? 4.0f - z * AG_MENU_RADIUS : 1.0e15f;
            float moonDistance;
            float4 moon = AG_MoonRay(MapTexture,float3(p, 4.0f), float3(0, 0, -1),
                float3(0, 0, 0), AG_MENU_RADIUS, float3(1, 0, 0),
                normalize(float3(0, 0.23f, 0.97f)), CMG_MENU_SUN, -1.0f,
                phase * 600.0f + 95.0f, 600.0f, moonDistance);
            if (moonDistance > 0.0f && moonDistance < earthDistance)
                color = lerp(color, moon.rgb, moon.a);
            return color;
        }

        float AG_MenuVisibility(VS_OUTPUT v)
        {
            float2 screenUV = float2(0.5f + 0.5f * v.vNdc.x, 0.5f - 0.5f * v.vNdc.y);
            float ownerY = 0.5f - 0.5f * v.vOwnerNdc.y;
            float ownerHeight = ddy(ownerY) / max(abs(ddy(v.vCorner.y)), 0.0000001f);
            float ownerTop = ownerY - v.vCorner.y * ownerHeight;
            float shiftPixels = abs(ownerTop) / max(abs(ddy(screenUV.y)), 0.0000001f);
            // upperleft is shown at y=-1 and hidden at y=-200. Fade well
            // before the panel reaches its hidden position, even if retained.
            return 1.0f - smoothstep(4.0f, 80.0f, shiftPixels);
        }

        float4 main(VS_OUTPUT v) : PDX_COLOR
        {
            // Stay opaque through the 300 ms logo entrance. After that
            // follow the panel out so it never covers the country map.
            float visible = v.vPhase < 9.0f / 256.0f ? 1.0f : AG_MenuVisibility(v);
            if (visible <= 0.0f) return float4(0, 0, 0, 0);

            float elapsedSeconds = saturate(v.vPhase) * (256.0f / 30.0f);
            float fade = 1.0f - smoothstep(5.8f, 7.6f, elapsedSeconds);
            if (fade <= 0.0f) return float4(0, 0, 0, 0);

            float aspect = abs(ddy(v.vNdc.y)) / max(abs(ddx(v.vNdc.x)), 0.0000001f);
            float2 uv = float2(0.5f + 0.5f * v.vNdc.x, 0.5f - 0.5f * v.vNdc.y);
            float2 sceneUV = uv;
            // The one-shot intro advances on its own 256-frame clock. Dividing
            // by the atlas stride (2816 / 256 = 11) synchronizes it with the
            // existing 2816-frame Earth before the cameras meet.
            float phase = saturate(v.vPhase) / 11.0f;

            if (elapsedSeconds < 5.55f)
            {
                // Start slightly wider and off-axis, then settle into the
                // exact composition used by the persistent menu globe.
                float settle = smoothstep(0.0f, 5.25f, elapsedSeconds);
                float approach = smoothstep(0.0f, 1.0f, -v.vPhase);
                float cameraScale = lerp(0.70f, 1.0f, settle) - 0.07f * approach;
                float2 pan = float2(-0.030f, 0.018f) * (1.0f - settle);
                float roll = 0.025f * (1.0f - smoothstep(0.0f, 4.8f, elapsedSeconds));
                float2 view = float2((uv.x - AG_MENU_CENTER.x) * aspect,
                    AG_MENU_CENTER.y - uv.y) - pan;
                float cs = cos(roll);
                float sn = sin(roll);
                float2 settledView = float2(view.x * cs - view.y * sn,
                    view.x * sn + view.y * cs) / cameraScale;
                sceneUV = float2(AG_MENU_CENTER.x + settledView.x / aspect,
                    AG_MENU_CENTER.y - settledView.y);
                // A restrained longitude drift gives the opening a physical
                // settle without changing the globe's final rotation phase.
                phase += 0.020f * (1.0f - smoothstep(0.0f, 4.25f, elapsedSeconds));
            }

            float3 color = AG_MenuScene(sceneUV, aspect, phase);
            if (elapsedSeconds < 2.65f)
            {
                // Reveal the scene out of deep space: first the blue limb and
                // a narrow warm terminator, then the full native exposure.
                float reveal = smoothstep(0.0f, 2.65f, elapsedSeconds);
                float exposure = lerp(0.10f, 1.0f, reveal);
                color *= exposure;

                float2 p = float2((sceneUV.x - AG_MENU_CENTER.x) * aspect,
                    AG_MENU_CENTER.y - sceneUV.y);
                float2 sphereXY = p / AG_MENU_RADIUS;
                float r2 = dot(sphereXY, sphereXY);
                float ratio = sqrt(max(r2, 0.0f));
                float z = sqrt(saturate(1.0f - r2));
                float3 n = normalize(float3(sphereXY, z));
                float3 sun = normalize(CMG_MENU_SUN);
                float ndl = dot(n, sun);
                float earthMask = 1.0f - smoothstep(0.995f, 1.012f, ratio);
                float terminator = exp2(-abs(ndl) * 30.0f) * earthMask;
                float limb = exp2(-abs(ratio - 0.995f) * 90.0f)
                    * (1.0f - smoothstep(1.020f, 1.045f, ratio));
                float revealLight = 1.0f - reveal;
                color += float3(1.0f, 0.39f, 0.16f) * terminator * (0.48f * revealLight);
                color += float3(0.035f, 0.22f, 0.55f) * limb * (0.34f * revealLight);
            }

            return float4(color * Color.rgb, visible * Color.a * fade);
        }
    ]]
}

BlendState BlendState {
    BlendEnable = yes
    SourceBlend = "src_alpha"
    DestBlend = "inv_src_alpha"
}

Effect Up {
    VertexShader = "VertexShader"
    PixelShader = "PixelShader"
}
Effect Down {
    VertexShader = "VertexShader"
    PixelShader = "PixelShader"
}
Effect Over {
    VertexShader = "VertexShader"
    PixelShader = "PixelShader"
}
Effect Disable {
    VertexShader = "VertexShader"
    PixelShader = "PixelShader"
}
