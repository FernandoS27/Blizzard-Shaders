// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emissive_translucent_candles`: EnvSceneBasicTranslucent's
// raw maps, lit everywhere but a sphere at the top of the bounds (the wick),
// the glow coloured along the gradient; never exposed nor dithered.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneCandlesTranslucent : ITranslucentGraph
{
    static float3 dyed(float4 base, Interpolants i)
    {
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord11().zw);
        return mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    }

    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float3 color = dyed(sampleMap(albedo, uv), i);
        // The object position's distance from the top of the bounds, past a
        // tenth of their height.
        float3 o = i.texcoord7().xyz;
        float dz = actor::boundsMax().z - o.z;
        float r = sqrt((o.x * o.x + o.y * o.y) + dz * dz);
        float glow = mat(Emissive) * (1.0 - saturate((r - actor::boundsMax().z * 0.100000001) * asfloat(0x411FFFFEu)));
        float3 ramp = sampleMapWith(tex89, gradientSampler, float2(saturate(glow), 0.0)).xyz;

        Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, env::standardUv(uv, i.texcoord12().xy)).x;
        s.metal = sampleMap(metal, env::standardUv(uv, i.texcoord8().xy)).x;
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord8().zw), i.texcoord9().zw, i.texcoord10().xy)).x;
        s.normal = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord10().zw)).xy);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }

    /// EnvSceneBasicTranslucent's, the tint scaled by the map's alpha first.
    public static float4 translucency(Surface s, Interpolants i)
    {
        float3 color = dyed(sampleMap(albedo, i.texcoord9().xy), i);
        float4 t = sampleMap(tex104, i.texcoord11().xy);
        return env::thinTranslucency(t, env::translucencyTint(t) * t.a * color);
    }
};
