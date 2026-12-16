// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_gBuffer_vertexOffset_growth_hellPortal`: an actor's
// fresnel-lit emissive colour, wetness, death darkening and highlight on a
// surface that grows in: cut by height between two cutoffs and by a map the
// vertex's TEXCOORD3 dissolves.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvGrowthPortal : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv = i.texcoord11();
        float3 n = unpackNormal(sampleMap(normal, uv.zw).xy);
        float3 viewVec = normalize(normalize(-i.viewPosition()));
        float f = actor::fresnel(dot(viewVec, normalize(tangentToView(n, i))), mat(FresnelDoubleSided), mat(FresnelPower),
                                 mat(FresnelSlope));
        f = invertBy(f, asSwitch(mat(FresnelInverse)));

        float4 base = sampleMap(albedo, uv.xy);
        float wet = actor::wetness();
        float3 color = lerp(base.xyz, mat(EmissiveColor).xyz, mat(EmissiveColorLerp) * f);
        color = color * ((saturate(1.0 - mat(Metalness) * 0.300000012) * -0.649999976) * wet + 1.0);
        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = actor::highlight(dot(viewVec, normalize(i.viewNormal())));

        float grown = saturate((i.texcoord7().z - mat(GrowthHeightCutoffMin)) /
                               (mat(GrowthHeightCutoffMax) - mat(GrowthHeightCutoffMin)));
        float dissolved = saturate((i.texcoord3().x * 2.0) * mat(AlphaDissolve) - 1.0 +
                                   sampleMap(tex94, i.texcoord12().zw).x);

        Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = mat(Roughness) * (wet * (mat(Metalness) * 0.24000001 - 0.800000012) + 1.0);
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = n;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), mat(EmissiveMultiplier) * f) /
                     readExposure(tex151, exposureSampler);
        s.coverage = 1.0;
        s.alpha = grown * dissolved;
        return s;
    }
};
