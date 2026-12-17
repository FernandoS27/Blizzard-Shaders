// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emissive_pulsing_layered_2_mask_blend`: the scene's pulsing
// glow (EnvScenePulsing) on one UV set, a packed mask (tex108: y the occlusion,
// z the glow's share), the detail normal added to the normal map's, and a noise
// read without its map transform.

#include "prelude.slangh"
__include "graphs/env/emissive/emissive";

namespace diablo4::env
{
/// pulseNoise without the map transform.
float pulseNoisePlain(float2 uv) { return saturate(pow(scrollingNoise(uv), mat(Power))); }
} // namespace diablo4::env

public struct EnvScenePulsingMaskBlend : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        PulsingUvs at = PulsingUvs(i);
        float2 uv = at.noise;
        float4 base = sampleMap(albedo, uv);
        float4 mask = sampleMap(env::layeredMaskMap, uv);
        float wave = env::pulseWave(at.speed);
        float glow = mask.z * sampleMap(emissiveMaskMap, uv).x * (mat(EmissiveMin) + env::pulseNoisePlain(uv) * wave) *
                     mat(EmissiveMultiplier);

        Surface s;
        s.albedo = env::pulseColor(base.rgb, wave, saturate(glow));
        s.roughness = roughnessLerp(saturate(sampleMap(roughness, uv).x), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(saturate(sampleMap(metal, uv).x));
        s.ao = mask.y;
        s.normal = unpackNormal(sampleMap(normal, uv).xy) + unpackNormal(sampleMap(detailNormalMap1, uv).xy);
        s.emission = env::pulseEmission(glow, ditherThreshold(i.position().xy));
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
