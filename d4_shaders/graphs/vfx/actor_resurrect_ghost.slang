// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The resurrection's player ghosts (V5 round 3, fork L2): `resurrect_playerGhost` and
// `resurrect_playerGhost_noAlbedo`, lit per pixel with no shadow map
// (nodes/vfx/actor_lighting_clear.slang). The hit flash over the colour, the armour's dye; a
// fresnel rim, two noises and a mask, the vertex's red, the height and the actor's sway make the
// alpha; the glow is the flash, a floor, the emissive map and the sway. The UV pairs are packed
// from TEXCOORD8 (D4_VFX_PAIR_<role>). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

#ifndef D4_VFX_PAIR_metal
#define D4_VFX_PAIR_metal 0
#endif
#ifndef D4_VFX_PAIR_ao
#define D4_VFX_PAIR_ao 0
#endif
#ifndef D4_VFX_PAIR_roughness
#define D4_VFX_PAIR_roughness 0
#endif
#ifndef D4_VFX_PAIR_alphaMask
#define D4_VFX_PAIR_alphaMask 0
#endif

namespace diablo4::resurrect
{
/// The glow's floor, and its gain on the actor's sway.
static const float kGlowFloor = 10.0;
static const float kSwayGlow = 40.0;
/// The baked colour's ramp from its low by its span, over the occlusion and the height.
static const float3 kBakedLow = float3(0.000057, 0.016068, 0.039947);
static const float3 kBakedSpan = float3(0.211987, 0.327958, 0.369879);
/// The occlusion's power in the baked colour.
static const float kBakedOcclusionPower = 1.2;

/// The hit flash's fresnel on the mesh's normal @p geom, which leans toward none by Hit Flash
/// NormalMap Influence, against @p V.
float hitFresnel(float3 geom, float3 V)
{
    float3 leaned = geom - mat(HitFlashNormalMapInfluence) * geom;
    return saturate(powExp2(abs(dot(V, leaned)), mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
}

/// @p albedo tinted by the hit flash, then toward its colour (no mask around the hit).
float3 flashed(actor::HitFlash flash, float3 albedo)
{
    float3 tinted = saturate((actor::hitFlashTint() - 1.0) * flash.tintWeight + 1.0) * albedo;
    return (flash.color - tinted) * saturate(flash.boosted) + tinted;
}
} // namespace diablo4::resurrect

/// Where the ghosts' vertex programs leave what their pixel programs read beside the pairs: the
/// object position's z, and the height in the bounds past the pairs (TEXCOORD13.x past
/// `resurrect_playerGhost`'s nine, TEXCOORD12.x past `_noAlbedo`'s eight).
public struct ResurrectGhostLayout
{
    [ForceInline] public static float objectZ(Interpolants i) { return i.texcoord7().z; }
    [ForceInline] public static float heightPastNine(Interpolants i) { return i.texcoord13().x; }
    [ForceInline] public static float heightPastEight(Interpolants i) { return i.texcoord12().x; }
};

/// Where a ghost's colour comes from, and what its alpha takes past the others.
public interface IResurrectAlbedo
{
    /// The colour (rgb) and its alpha (w).
    static float4 color(Interpolants i);
    /// The colour flashed, @p flashed, dyed.
    static float3 dye(float3 flashed);
    /// The height in the bounds the vertex leaves.
    static float height(Interpolants i);
    /// The alpha's last factor.
    static float alphaTail(Interpolants i);
}

/// `resurrect_playerGhost`: the albedo map on its pair, dyed as the skinned uber's.
public struct ResurrectAlbedoMapped : IResurrectAlbedo
{
    public static float4 color(Interpolants i) { return sampleMap(albedo, vfxPair(i, D4_VFX_PAIR_color)); }
    public static float3 dye(float3 flashed) { return VfxActorSkinned.dye(flashed); }
    public static float height(Interpolants i) { return ResurrectGhostLayout.heightPastNine(i); }
    public static float alphaTail(Interpolants i) { return 1.0; }
};

/// `resurrect_playerGhost_noAlbedo`: a colour baked from the occlusion map and the object
/// position's height over the bounds', undyed; the mask taken twice.
public struct ResurrectAlbedoBaked : IResurrectAlbedo
{
    public static float4 color(Interpolants i)
    {
        float occluded = sampleMap(ao, vfxPair(i, D4_VFX_PAIR_ao)).x;
        float up = ResurrectGhostLayout.objectZ(i) / (actor::boundsMax().z - actor::boundsMin().z);
        float ramp = (up * occluded) * (up + powExp2(occluded, resurrect::kBakedOcclusionPower));
        return float4(ramp * resurrect::kBakedSpan + resurrect::kBakedLow, 1.0);
    }
    public static float3 dye(float3 flashed) { return flashed; }
    public static float height(Interpolants i) { return ResurrectGhostLayout.heightPastEight(i); }
    public static float alphaTail(Interpolants i) { return sampleMap(vfx::ghostAlphaMask, vfxPair(i, D4_VFX_PAIR_alphaMask)).x; }
};

/// The ghost: its colour (A) under the hit flash and dyed, the normal map on the mesh's tangent
/// frame turned to two-sided back faces, the metal, roughness and occlusion maps; its emission
/// the colour by the glow over the exposure. Fogged with the volumes.
public struct VfxResurrectGhost<A : IResurrectAlbedo> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float3 V = normalize(-P);
        actor::HitFlash flash = actor::HitFlash(resurrect::hitFresnel(i.viewNormal(), V), P);
        float3 mapped = normalize(tangentToView(unpackNormal(sampleMap(normal, vfxPair(i, D4_VFX_PAIR_normal)).xy), i));
        float rim = actor::fresnel(dot(normalize(V), mapped), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        rim = invertBy(rim, saturate(ceil(1.0 - mat(FresnelInverse))));
        float4 color = A.color(i);
        float3 flashedColor = resurrect::flashed(flash, color.xyz);
        float glow = ((flash.boosted + resurrect::kGlowFloor) +
                      sampleMap(emissiveMaskMap, vfxPair(i, D4_VFX_PAIR_emissive)).x * mat(EmissiveTextureMultiplier)) +
                     actor::ghostSway() * resurrect::kSwayGlow;
        float vertical = mat(VerticalAlphaGradient) * (A.height(i) - 1.0) + 1.0;
        float soft = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(AlphaSoftDistance));
        float sway = actor::ghostSway() * 0.5 + 0.5;
        float alpha = ((((((((color.w * i.color0().x) * rim) * sampleMap(vfx::noiseMap2, vfxPair(i, D4_VFX_PAIR_noise2)).x) *
                           sampleMap(vfx::noiseMap1, vfxPair(i, D4_VFX_PAIR_noise1)).x) *
                          sampleMap(vfx::ghostAlphaMask, vfxPair(i, D4_VFX_PAIR_alphaMask)).x) * vertical) * sway) * soft) *
                      mat(AlphaBrightnessGlobal) * A.alphaTail(i);
        float3 albedo = saturate(A.dye(flashedColor));
        float occluded = saturate(sampleMap(ao, vfxPair(i, D4_VFX_PAIR_ao)).x);
        pixellight::Pixel px = pixellight::pixel(P, VfxLitFacingTwoSided.turn(mapped, i), V, albedo,
                                                 saturate(sampleMap(metal, vfxPair(i, D4_VFX_PAIR_metal)).x),
                                                 saturate(sampleMap(roughness, vfxPair(i, D4_VFX_PAIR_roughness)).x));
        float3 lit = actorlight::shadeClear(px, occluded, albedo * (glow / viewExposure()), passSampler3);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
