// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_gBuffer_vertexOffset_growth_hellPortal`: an actor's
// fresnel-lit emissive colour, wetness, death darkening and highlight on a
// surface that grows in: cut by height between two cutoffs and by a map the
// vertex's TEXCOORD3 dissolves.

#include "prelude.slangh"

/// The portal's sets: the object position on TEXCOORD7, the vertex's dissolve on 3,
/// the albedo and the normal on 11, the dissolve map on 12.zw.
struct GrowthPortalUvs
{
    float2 albedo, normal, dissolve;
    float height, dissolveSeed;

    __init(Interpolants i)
    {
        split(i.texcoord11(), albedo, normal);
        dissolve = i.texcoord12().zw;
        height = i.texcoord7().z;
        dissolveSeed = i.texcoord3().x;
    }
};

public struct EnvGrowthPortal : IGraph
{
    /// The actors' wetness: metal spares a third of the darkening, and the roughness
    /// falls by 0.8 less a quarter of the metal.
    static const float kWetMetalSpares = 0.3;
    static const float kWetDarkening = -0.65;
    static const float kWetRoughMetal = 0.24000001;
    static const float kWetRoughBase = 0.8;

    public static Surface evaluate(Interpolants i)
    {
        GrowthPortalUvs uv = GrowthPortalUvs(i);
        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 viewVec = normalize(normalize(-i.viewPosition()));
        float f = actor::fresnel(dot(viewVec, normalize(tangentToView(n, i))), mat(FresnelDoubleSided), mat(FresnelPower),
                                 mat(FresnelSlope));
        f = invertBy(f, asSwitch(mat(FresnelInverse)));

        float4 base = sampleMap(albedo, uv.albedo);
        float wet = actor::wetness();
        float3 color = lerp(base.xyz, mat(EmissiveColor).xyz, mat(EmissiveColorLerp) * f);
        color = color * ((saturate(1.0 - mat(Metalness) * kWetMetalSpares) * kWetDarkening) * wet + 1.0);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(viewVec, normalize(i.viewNormal())));

        float grown = saturate((uv.height - mat(GrowthHeightCutoffMin)) /
                               (mat(GrowthHeightCutoffMax) - mat(GrowthHeightCutoffMin)));
        float dissolved = saturate((uv.dissolveSeed * 2.0) * mat(AlphaDissolve) - 1.0 +
                                   sampleMap(env::portalDissolveMap, uv.dissolve).x);

        Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = mat(Roughness) * (wet * (mat(Metalness) * kWetRoughMetal - kWetRoughBase) + 1.0);
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = n;
        s.emission = unexposed(mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), mat(EmissiveMultiplier) * f));
        s.coverage = 1.0;
        s.alpha = grown * dissolved;
        return s;
    }
};
