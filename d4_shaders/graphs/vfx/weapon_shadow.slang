// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `Weapon_firstKhazra_Shadow` (V5 round 3, fork H): the shadow a weapon trails, a model surface
// laid over the scene. A noise scrolls under a distortion that scrolls itself; its levels pick
// the colour along the colour map and its glow, and the vertex's fresnel (TEXCOORD9) cuts it.
// The colour takes the uber's recolour, the hostile tint, the water and the fog.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend";

/// Where the shadow's vertex program leaves what it passes: three UV pairs from TEXCOORD7, the
/// vertex's fresnel on TEXCOORD9.
public struct VfxWeaponShadowLayout
{
    [ForceInline] public static float2 warpUv(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 noiseUv(Interpolants i) { return i.texcoord7().zw; }
    [ForceInline] public static float2 cutUv(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float fresnel(Interpolants i) { return i.texcoord9().x; }
};

/// The distortion's V scale and scroll, per second.
static const float kShadowWarpScaleV = 0.5;
static const float kShadowWarpScroll = 0.5;
/// The noise's offset, how far the distortion throws it, and its scroll per second, in U and V:
/// the distortion is read 0..1 and centred by the offset.
static const float kShadowNoiseOffsetU = -0.13;
static const float kShadowNoiseThrowU = 0.26;
static const float kShadowNoiseScrollU = 0.1;
static const float kShadowNoiseOffsetV = asfloat(0xBCD4FDF3u);
static const float kShadowNoiseThrowV = asfloat(0x3D54FDF3u);
static const float kShadowNoiseScrollV = 0.3;
/// The V the colour map is read at.
static const float kShadowColorV = asfloat(0x3ECCCCCCu);
/// The power the doubled noise is raised to: the glow that the fresnel cuts.
static const float kShadowGlowPower = 1.5;

/// The noise's levels: Noise01 In Black..In White onto Out Black..Out White.
float vfxShadowLevels(float noise)
{
    float t = saturate((noise - mat(Noise01InBlack)) / (mat(Noise01InWhite) - mat(Noise01InBlack)));
    return saturate(t * (mat(Noise01OutWhite) - mat(Noise01OutBlack)) + mat(Noise01OutBlack));
}

/// The shadow: its colour at the noise's levels, recoloured, tinted, wet and glowing by the
/// levels; its alpha the doubled fresnel by the glow and the alpha map (pair 2), by Alpha
/// Multipler.
public struct VfxWeaponShadow : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 at = VfxWeaponShadowLayout.warpUv(i);
        float2 warpUv = float2(at.x, scene::time() * kShadowWarpScroll + mad(kShadowWarpScaleV, at.y, 0.0));
        float2 warp = sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, warpUv).xy;
        float2 base = VfxWeaponShadowLayout.noiseUv(i);
        float2 noiseUv = float2(((base.x + kShadowNoiseOffsetU) + warp.x * kShadowNoiseThrowU) - scene::time() * kShadowNoiseScrollU,
                                ((base.y + kShadowNoiseOffsetV) + warp.y * kShadowNoiseThrowV) + scene::time() * kShadowNoiseScrollV);
        float noise = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noiseUv).x;
        float levels = vfxShadowLevels(noise);

        float3 color = sampleMap(vfx::colorMap, float2(levels, kShadowColorV)).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float3 albedo = vfxHostileTint(recolored);
        float glow = saturate(powExp2(noise * 2.0, kShadowGlowPower));
        float emission = mat(EmissiveMultiplier) * levels;
        float cut = sampleMap(vfx::shapeMap, VfxWeaponShadowLayout.cutUv(i)).x;
        float3 exposed = matOn(ExposureCompensationEnabled) ? albedo / viewExposure() : albedo;
        float alpha = mat(AlphaMultipler) * saturate(((VfxWeaponShadowLayout.fresnel(i) * 2.0) * glow) * cut);
        float3 wet = vfxWaterAlbedo(exposed);
        float lit = scene::emissionScale() * (emission * mat(RemotePlayerAlphaFadeValue));
        return float4(VfxBlendFogPlain.apply(i, lit * wet + wet), alpha);
    }
};
