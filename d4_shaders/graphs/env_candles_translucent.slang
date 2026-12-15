// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emissive_translucent_candles`: EnvSceneBasicTranslucent's
// raw maps, lit everywhere but a sphere at the top of the bounds (the wick),
// the glow coloured along the gradient; never exposed nor dithered.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneCandlesTranslucent : ID4TranslucentGraph
{
    static float3 dyed(float4 base, D4Interpolants i)
    {
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord11().zw);
        return mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    }

    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float3 color = dyed(d4Sample(albedo, uv), i);
        // The object position's distance from the top of the bounds, past a
        // tenth of their height.
        float3 o = i.texcoord7().xyz;
        float dz = d4BoundsMax().z - o.z;
        float r = sqrt((o.x * o.x + o.y * o.y) + dz * dz);
        float glow = mat(Emissive) * (1.0 - saturate((r - d4BoundsMax().z * 0.100000001) * asfloat(0x411FFFFEu)));
        float3 ramp = d4SampleWith(tex89, gradientSampler, float2(saturate(glow), 0.0)).xyz;

        D4Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = d4Sample(roughness, d4StandardUv(uv, i.texcoord12().xy)).x;
        s.metal = d4Sample(metal, d4StandardUv(uv, i.texcoord8().xy)).x;
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord8().zw), i.texcoord9().zw, i.texcoord10().xy)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord10().zw)).xy);
        s.emission = glow;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }

    /// EnvSceneBasicTranslucent's, the tint scaled by the map's alpha first.
    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float3 color = dyed(d4Sample(albedo, i.texcoord9().xy), i);
        float4 t = d4Sample(tex104, i.texcoord11().xy);
        float luma = d4LumaRec709(t.rgb);
        float3 tint = mat(ColorFromTranslucency) > 0.5 ? t.rgb : mat(TranslucencyColor).xyz * (luma * 3.0);
        bool on = (saturate(luma * 30.0) < 0.100000001 ? 0.0 : 1.0) > 0.5;
        return d4ThinTranslucency(on, tint * t.a * color);
    }
};
