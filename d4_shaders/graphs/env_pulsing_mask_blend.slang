// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emissive_pulsing_layered_2_mask_blend`: the scene's pulsing
// glow (EnvScenePulsing) on one UV set, a packed mask (tex108: y the occlusion,
// z the glow's share), the detail normal added to the normal map's, and a noise
// read without its map transform.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// pulseNoise without the map transform.
float pulseNoisePlain(float2 uv)
{
    float t = scene::time() * mat(Speed1);
    float2 a = uv - t * float2(0.899999976, 1.05299997);
    float2 b = t + uv * 1.10000002;
    return saturate(pow(sampleMap(tex19, a).x * 2.0 * sampleMap(tex19, b).x, mat(Power)));
}
} // namespace diablo4::env

public struct EnvScenePulsingMaskBlend : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float4 base = sampleMap(albedo, uv);
        float4 mask = sampleMap(tex108, uv);
        float wave = env::pulseWave(i.texcoord8().w);
        float glow = mask.z * sampleMap(tex86, uv).x * (mat(EmissiveMin) + env::pulseNoisePlain(uv) * wave) *
                     mat(EmissiveMultiplier);

        Surface s;
        s.albedo = env::pulseColor(base.rgb, wave, saturate(glow));
        s.roughness = roughnessLerp(saturate(sampleMap(roughness, uv).x), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(saturate(sampleMap(metal, uv).x));
        s.ao = mask.y;
        s.normal = unpackNormal(sampleMap(normal, uv).xy) + unpackNormal(sampleMap(tex212, uv).xy);
        s.emission = env::pulseEmission(glow, ditherThreshold(i.position().xy));
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
