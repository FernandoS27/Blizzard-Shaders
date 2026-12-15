// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC actors' maps with the colour as it is (no ColorIntensity):
// `igc_actor_gbuff_lit_pbr_emissive` and its two-sided program, whose glow
// IGCEmissiveMultiplier scales, and `igc_bloodswipe_NKU`, whose alpha fades
// along the albedo's V.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

float2 d4IgcEmissiveUv(D4Interpolants i)
{
    return mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord8().xy : i.texcoord7().xy;
}

public struct EnvIgcActorEmissive : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10();
        float4 base = d4Sample(albedo, uv23.xy);

        D4Surface s;
        s.albedo = base.rgb;
        s.roughness = d4IgcRoughness(i.texcoord7().xy);
        s.metal = d4Sample(metal, uv01.xy).x;
        s.ao = d4Sample(ao, uv01.zw).x;
        s.normal = d4IgcNormal(uv23.zw);
        s.emission = d4Sample(tex86, d4IgcEmissiveUv(i)).x * mat(IGCEmissiveMultiplier);
        s.coverage = 1.0;
        s.alpha = base.a;
        return s;
    }
};

public struct EnvIgcBloodSwipe : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord9(), uv23 = i.texcoord10();
        float4 base = d4Sample(albedo, uv01.zw);

        D4Surface s;
        s.albedo = base.rgb;
        s.roughness = d4IgcRoughness(i.texcoord7().xy);
        s.metal = d4Sample(metal, uv01.xy).x;
        s.ao = d4Sample(ao, uv23.xy).x;
        s.normal = d4IgcNormal(uv23.zw);
        s.emission = d4Sample(tex86, d4IgcEmissiveUv(i)).x;
        s.coverage = 1.0;
        s.alpha = pow(base.a * pow((uv01.w + 1.0) * 0.5, mat(Alpha1)), mat(Alpha2));
        return s;
    }
};
