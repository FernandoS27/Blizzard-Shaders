// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_opaque_emissive_mult_pbr`: plain maps on four UV sets; the glow (two
// masks and the emissive map) tints the albedo through a colour ramp.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneEmissiveMultPbr : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float glow = saturate(d4Sample(tex12, uv45.zw).x * 2.0 * d4Sample(tex19, uv23.zw).x) *
                     mat(EmissiveMultiplier) * d4Sample(tex86, uv67.xy).x;
        float2 at = float2(saturate(glow), 0.0);
        float3 ramp = d4SampleWith(tex89, gradientSampler, at).xyz;

        D4Surface s;
        s.albedo = lerp(d4Sample(albedo, uv01.zw).xyz, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = d4Sample(roughness, uv67.zw).x;
        s.metal = d4Sample(metal, uv01.xy).x;
        s.ao = d4Sample(ao, uv23.xy).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv45.xy).xy);
        s.emission = glow;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
