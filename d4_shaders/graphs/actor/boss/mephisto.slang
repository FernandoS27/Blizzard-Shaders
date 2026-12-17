// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Mephisto's effect actor (`vfx_actor_unique_mephisto`): the monsters' emissive maps
// and vertex colour, without the hit flash, the blood or any coverage test.

#include "prelude.slangh"

struct MephistoVfxUvs
{
    float2 metal, ao, emissive, albedo, emissiveColor, normal;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), emissive, albedo);
        split(i.texcoord14(), emissiveColor, normal);
    }
};

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the emissive colour map
/// and the normal in 14.
public struct MephistoVfx : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MephistoVfxUvs uv = MephistoVfxUvs(i);
        actor::Pixel px = actor::Pixel(i);

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);

        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);

        float metalMap = sampleMap(metal, uv.metal).x;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float3 vertexColor = mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0;
        color = (matOn(UseVertexColor) ? vertexColor * color : color) * wet.darkening(metalMap);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = sampleMap(roughness, px.uv0.xy).x *
                      (wet.amount * (metalMap * kWetHero.w + -kWetHero.z) + 1.0);
        s.metal = boostedMetal(metalMap);
        s.ao = mat(AOMultiplier) * sampleMap(ao, uv.ao).x;
        s.viewNormal = mul(n, px.tbn);
        s.emission = actor::emitted(highlight, (mat(EmissiveTextureMultiplier) * (mask + emMap)) *
                                    mat(EmissiveMultiplier));
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
