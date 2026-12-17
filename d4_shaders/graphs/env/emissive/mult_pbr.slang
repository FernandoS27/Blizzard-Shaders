// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_opaque_emissive_mult_pbr`: plain maps on four UV sets; the glow (two
// masks and the emissive map) tints the albedo through a colour ramp.

#include "prelude.slangh"

/// The charred PBR programs' maps on four interpolants: metal and the albedo, then
/// the occlusion, the normal, the burn and the second mask in each program's order,
/// then the glow and the roughness.
public struct CharredPbrUvs
{
    public float2 metal, albedo, ao, normal, burn, mask, emissive, roughness;

    /// The props': the occlusion and the normal, then the burn and the second mask.
    public static CharredPbrUvs prop(Interpolants i)
    {
        CharredPbrUvs u;
        split(i.texcoord7(), u.metal, u.albedo);
        split(i.texcoord8(), u.ao, u.normal);
        split(i.texcoord9(), u.burn, u.mask);
        split(i.texcoord10(), u.emissive, u.roughness);
        return u;
    }

    /// The scene's: the occlusion and the burn, then the normal and the second mask.
    public static CharredPbrUvs scene(Interpolants i)
    {
        CharredPbrUvs u;
        split(i.texcoord7(), u.metal, u.albedo);
        split(i.texcoord8(), u.ao, u.burn);
        split(i.texcoord9(), u.normal, u.mask);
        split(i.texcoord10(), u.emissive, u.roughness);
        return u;
    }
};

public struct EnvSceneEmissiveMultPbr : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        CharredPbrUvs uv = CharredPbrUvs.scene(i);
        float glow = saturate(sampleMap(env::emissiveMask2Map, uv.mask).x * 2.0 * sampleMap(env::burnMap, uv.burn).x) *
                     mat(EmissiveMultiplier) * sampleMap(emissiveMaskMap, uv.emissive).x;
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;

        Surface s;
        s.albedo = lerp(sampleMap(albedo, uv.albedo).xyz, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, uv.roughness).x;
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
