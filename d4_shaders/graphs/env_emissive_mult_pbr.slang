// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_opaque_emissive_mult_pbr`: plain maps on four UV sets; the glow (two
// masks and the emissive map) tints the albedo through a colour ramp.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneEmissiveMultPbr : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float glow = saturate(sampleMap(tex12, uv45.zw).x * 2.0 * sampleMap(tex19, uv23.zw).x) *
                     mat(EmissiveMultiplier) * sampleMap(tex86, uv67.xy).x;
        float2 at = float2(saturate(glow), 0.0);
        float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;

        Surface s;
        s.albedo = lerp(sampleMap(albedo, uv01.zw).xyz, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, uv67.zw).x;
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = sampleMap(ao, uv23.xy).x;
        s.normal = unpackNormal(sampleMap(normal, uv45.xy).xy);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
