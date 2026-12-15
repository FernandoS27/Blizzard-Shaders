// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_gBuffer_vertexOffset_growth_hellPortal`: an actor's
// fresnel-lit emissive colour, wetness, death darkening and highlight on a
// surface that grows in: cut by height between two cutoffs and by a map the
// vertex's TEXCOORD3 dissolves.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvGrowthPortal : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv = i.texcoord11();
        float3 n = d4UnpackNormal(d4Sample(normal, uv.zw).xy);
        float3 v = normalize(normalize(-i.viewPosition()));
        float f = d4ActorFresnel(dot(v, normalize(d4TangentToView(n, i))), mat(FresnelDoubleSided), mat(FresnelPower),
                                 mat(FresnelSlope));
        f = (f * -2.0 + 1.0) * saturate(ceil(mat(FresnelInverse))) + f;

        float4 base = d4Sample(albedo, uv.xy);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float3 color = lerp(base.xyz, mat(EmissiveColor).xyz, mat(EmissiveColorLerp) * f);
        color = color * ((saturate(1.0 - mat(Metalness) * 0.300000012) * -0.649999976) * wet + 1.0);
        float death = d4DeathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(i.viewNormal()))) *
                                                     mat(ChrHighlightFresnelPower));

        float grown = saturate((i.texcoord7().z - mat(GrowthHeightCutoffMin)) /
                               (mat(GrowthHeightCutoffMax) - mat(GrowthHeightCutoffMin)));
        float dissolved = saturate((i.texcoord3().x * 2.0) * mat(AlphaDissolve) - 1.0 +
                                   d4Sample(tex94, i.texcoord12().zw).x);

        D4Surface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = mat(Roughness) * (wet * (mat(Metalness) * 0.24000001 - 0.800000012) + 1.0);
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = n;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), mat(EmissiveMultiplier) * f) /
                     d4Exposure(tex151, exposureSampler);
        s.coverage = 1.0;
        s.alpha = grown * dissolved;
        return s;
    }
};
