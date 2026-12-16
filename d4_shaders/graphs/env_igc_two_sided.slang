// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_actor_gbuff_lit_pbr_2sided`: the IGC actor's maps with the colour as it
// is, its alpha dithered against the blue noise as the actors' hair does.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvIgcActorTwoSided : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10();
        float4 base = sampleMap(albedo, uv01.zw);
        // The facing fade's distance is baked to zero: a face seen at all is whole.
        float facing = saturate(abs(dot(normalize(-i.viewPosition()), i.viewNormal())) / 0.0);
        float2 emissiveUv = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord8().xy : i.texcoord7().xy;

        Surface s;
        s.albedo = base.rgb;
        s.roughness = env::igcRoughness(i.texcoord7().xy);
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = sampleMap(ao, uv23.xy).x;
        s.normal = env::igcNormal(uv23.zw);
        s.emission = sampleMap(tex86, emissiveUv).x * mat(EmissiveMultiplier);
        s.coverage = 1.0;
        s.alpha = hairDither((base.a * facing) * mat(AlphaBrightnessGlobal), i.position().xy);
        return s;
    }
};
