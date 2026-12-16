// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC actors' maps with the colour as it is (no ColorIntensity):
// `igc_actor_gbuff_lit_pbr_emissive` and its two-sided program, whose glow
// IGCEmissiveMultiplier scales, and `igc_bloodswipe_NKU`, whose alpha fades
// along the albedo's V.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
float2 igcEmissiveUv(Interpolants i)
{
    return mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord8().xy : i.texcoord7().xy;
}
} // namespace diablo4::env

public struct EnvIgcActorEmissive : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10();
        float4 base = sampleMap(albedo, uv23.xy);

        Surface s;
        s.albedo = base.rgb;
        s.roughness = env::igcRoughness(i.texcoord7().xy);
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = sampleMap(ao, uv01.zw).x;
        s.normal = env::igcNormal(uv23.zw);
        s.emission = sampleMap(tex86, env::igcEmissiveUv(i)).x * mat(IGCEmissiveMultiplier);
        s.coverage = 1.0;
        s.alpha = base.a;
        return s;
    }
};

public struct EnvIgcBloodSwipe : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10();
        float4 base = sampleMap(albedo, uv01.zw);

        Surface s;
        s.albedo = base.rgb;
        s.roughness = env::igcRoughness(i.texcoord7().xy);
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = sampleMap(ao, uv23.xy).x;
        s.normal = env::igcNormal(uv23.zw);
        s.emission = sampleMap(tex86, env::igcEmissiveUv(i)).x;
        s.coverage = 1.0;
        s.alpha = pow(base.a * pow((uv01.w + 1.0) * 0.5, mat(Alpha1)), mat(Alpha2));
        return s;
    }
};
