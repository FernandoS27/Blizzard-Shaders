// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_SLA_amalgam_monster_opaque_subsurface_pbr`: the monster skin without the rim glow
// and the override colour; its emissive colour is two maps added, its emission a
// third map's cubed glow, lifted by a vertex value and lerped by the world dye mask.

#include "prelude.slangh"

/// The pulse mask's power and gain.
static const float kAmalgamPulsePower = 3.0;
static const float kAmalgamPulseGain = 5.0;

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal and the
/// translucency in 14; the emissive mask in 15.zw, the glow and the first colour map in
/// 16, the second colour map and the world dye mask in 17.
public struct IgcAmalgamLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.albedo);
        split(i.texcoord13(), u.subsurface, u.maps.ao);
        split(i.texcoord14(), u.maps.normal, u.translucency);
        u.maps.emissive = i.texcoord15().zw;
        u.maps.emissiveColor = i.texcoord16().zw;
        return u;
    }
};

struct IgcAmalgamSkinUvs
{
    float vertexMask, vertexGlow;
    float2 pulseMask, emissiveColor2, worldDyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        pulseMask = i.texcoord16().xy;
        split(i.texcoord17(), emissiveColor2, worldDyeMask);
        vertexGlow = i.texcoord18().x;
    }
};

public struct IgcAmalgamSkin : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcAmalgamSkinUvs uvs = IgcAmalgamSkinUvs(i);
        MonsterUvs uv = IgcAmalgamLayout.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;
        float vertexGlow = uvs.vertexGlow;

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, i.tangentFrame());

        // Emission: the mask by the emissive map; the colour from two maps added.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emLerp = saturate((mask * sampleMap(actor::emissive2Map, uv.maps.emissive).x) * mat(EmissiveColorLerp) +
                                vertexGlow);
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture
                             ? sampleMap(actor::emissiveColorMap, uv.maps.emissiveColor).xyz +
                                 sampleMap(actor::emissiveColor2Map, uvs.emissiveColor2).xyz
                             : mat(EmissiveColor).xyz;

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        actor::Frost frost =
            actor::Frost((actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) *
                          (1.0 - sampleMap(subsurfaceMaskMap, uv.subsurface).x)) * actor::surfaceState().y);

        float3 color = lerp(sampleMap(albedo, uv.maps.albedo).xyz, emColor, emLerp);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        // The glow: the third map cubed, five times, at least 1, by the mask.
        float glow = mat(EmissiveTextureMultiplier) *
                     (max(powExp2(sampleMap(actor::pulseMaskMap, uvs.pulseMask).x, kAmalgamPulsePower) *
                          kAmalgamPulseGain, 1.0) * mask + vertexGlow);
        glow = lerp(glow, mat(EmissiveMultiplier2) * glow, sampleMap(worldDyeMask, uvs.worldDyeMask).x);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, px.uv0.xy).x) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, blood.emissionScale() * glow + hit.emission());
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
