// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emissive_pulsing_layered_2_mask_blend`: the scene's pulsing
// glow (EnvScenePulsing) on one UV set, a packed mask (tex108: y the occlusion,
// z the glow's share), the detail normal added to the normal map's, and a noise
// read without its map transform.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// d4PulseNoise without the map transform.
float d4PulseNoisePlain(float2 uv)
{
    float t = d4Time() * mat(Speed1);
    float2 a = uv - t * float2(0.899999976, 1.05299997);
    float2 b = t + uv * 1.10000002;
    return saturate(pow(d4Sample(tex19, a).x * 2.0 * d4Sample(tex19, b).x, mat(Power)));
}

public struct EnvScenePulsingMaskBlend : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float4 base = d4Sample(albedo, uv);
        float4 mask = d4Sample(tex108, uv);
        float wave = d4PulseWave(i.texcoord8().w);
        float glow = mask.z * d4Sample(tex86, uv).x * (mat(EmissiveMin) + d4PulseNoisePlain(uv) * wave) *
                     mat(EmissiveMultiplier);

        D4Surface s;
        s.albedo = d4PulseColor(base.rgb, wave, saturate(glow));
        s.roughness = d4RoughnessLerp(saturate(d4Sample(roughness, uv).x), mat(EnvRoughnessLerp));
        s.metal = saturate(saturate(d4Sample(metal, uv).x) * 1.20000005);
        s.ao = mask.y;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy) + d4UnpackNormal(d4Sample(tex212, uv).xy);
        s.emission = d4PulseEmission(glow, d4DitherThreshold(i.position().xy));
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
