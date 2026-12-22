// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The soft fringe of the heroes' hair (`hero_hair_high`, `hero_armorHair_store_high`): their
// second pass, blended over the hair their first cut out. The surface is the first pass's own
// (graphs/actor/hair/strands.slang, armor.slang), its coverage neither cut out nor dithered but
// the alpha, lit forward (nodes/vfx/actor_lighting_hair.slang) and fogged with the volumes. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/actor/hair/armor";
__include "graphs/actor/hair/strands";
__include "graphs/actor/hero/hero";
__include "graphs/vfx/actor_blend_lit";

/// Coverage under this draws nothing.
static const float kHairFringeCutoff = 0.001;

/// A fringe's hair: the first pass's, and its coverage before the dissolve.
public interface IHairFringe
{
    static actor::Hair hair(Interpolants i);
    static float coverage(Interpolants i);
}

/// `hero_hair_high`'s.
public struct HairFringeHigh : IHairFringe
{
    public static actor::Hair hair(Interpolants i)
    {
        return HeroHair<HeroDissolveOff, HeroHairHigh, ClipVolumeOff>.whole(i);
    }
    public static float coverage(Interpolants i) { return HeroHairHigh.coverage(i); }
};

/// `hero_armorHair_store_high`'s places and colour, undyed all Spill Color where Color Alpha
/// Spill says.
public struct ArmorHairStoreSpilled : IArmorHairLayout
{
    public static float2 normalUv(Interpolants i) { return ArmorHairStore.normalUv(i); }
    public static float2 albedoUv(Interpolants i) { return ArmorHairStore.albedoUv(i); }
    public static float2 dyeRampUv(Interpolants i) { return ArmorHairStore.dyeRampUv(i); }
    public static float2 dyeMaskUv(Interpolants i) { return ArmorHairStore.dyeMaskUv(i); }
    public static float2 emissiveMaskUv(Interpolants i) { return ArmorHairStore.emissiveMaskUv(i); }
    public static float2 emissiveUv(Interpolants i) { return ArmorHairStore.emissiveUv(i); }
    public static float3 color(float4 albedoMap)
    {
        return matOn(ColorAlphaSpill) ? mat(SpillColor).xyz : ArmorHairStore.color(albedoMap);
    }
    public static float roughnessMap(Interpolants i) { return ArmorHairStore.roughnessMap(i); }
    public static float edge(float facing) { return ArmorHairStore.edge(facing); }
    public static float3 strand(float3 normal, float4 tangent, float3 bitangent, Interpolants i)
    {
        return ArmorHairStore.strand(normal, tangent, bitangent, i);
    }
};

/// `hero_armorHair_store_high`'s.
public struct HairFringeArmor : IHairFringe
{
    private typealias Armor = HeroArmorHair<HeroDissolveOff, ClipVolumeOff, ArmorHairStoreSpilled>;
    public static actor::Hair hair(Interpolants i) { return Armor.whole(i); }
    public static float coverage(Interpolants i) { return Armor.coverage(i); }
};

/// The fringe @p F: its coverage through the dissolve @p D and the clipping volume @p V, thinned
/// where the strands face away, by Alpha Brightness Global.
public struct HairFringe<F : IHairFringe, D : IHeroDissolve, V : IClipVolume> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        actor::Hair hair = F.hair(i);
        float coverage = F.coverage(i);
        portableClip(coverage - kHairFringeCutoff);
        float dissolved = V.apply(D.alpha(coverage, actor::boundsAngle(px.objectPos), i), i);
        float edge = saturate(abs(dot(px.viewDir, px.geomNormal)) / mat(HairEdgeMaskingAmount));

        float3 N = VfxLitFacingAlways.turn(normalize(hair.surface.viewNormal), i);
        hairlight::HairPixel h = hairlight::pixel(
            px.viewPos, N, px.viewDir, hair.strand, saturate(hair.surface.albedo), saturate(hair.surface.roughness),
            saturate(mat(HairSpecularReflectance)), hair.shift, mat(HairScattering));
        float3 lit = hairlight::shade(h, saturate(hair.surface.ao), hair.surface.emission, passSampler3);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, px.viewPos, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy,
                                             passSampler1, exposureSampler),
                      dissolved * edge * mat(AlphaBrightnessGlobal));
    }
};
