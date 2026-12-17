// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emissive_translucent_candles`: EnvSceneBasicTranslucent's
// raw maps, lit everywhere but a sphere at the top of the bounds (the wick),
// the glow coloured along the ramp; never exposed nor dithered.

#include "prelude.slangh"

/// The object position, then the translucent scenes' sets one along (TEXCOORD8-12).
struct CandlesUvs
{
    env::SceneTranslucentUvs sets;
    float3 objectPos;

    __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        sets = env::sceneTranslucentUvs(i.texcoord8(), i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12());
    }
}

public struct EnvSceneCandlesTranslucent : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        CandlesUvs at = CandlesUvs(i);
        env::OwnUvs uv = at.sets.own;
        float3 color = env::dyedAlbedo(sampleMap(albedo, uv.maps.albedo).rgb, uv.maps.dyeMask, i);
        float glow = env::wickGlow(at.objectPos);
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;

        Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, uv.pick(uv.roughness)).x;
        s.metal = sampleMap(metal, uv.pick(uv.metal)).x;
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }

    /// EnvSceneBasicTranslucent's, the tint scaled by the map's alpha first.
    public static float4 translucency(Surface s, Interpolants i)
    {
        env::SceneTranslucentUvs uv = CandlesUvs(i).sets;
        float3 color = env::dyedAlbedo(sampleMap(albedo, uv.own.maps.albedo).rgb, uv.own.maps.dyeMask, i);
        float4 t = sampleMap(env::translucencyMap, uv.translucency);
        return env::thinTranslucency(t, env::translucencyTint(t) * t.a * color);
    }
};
