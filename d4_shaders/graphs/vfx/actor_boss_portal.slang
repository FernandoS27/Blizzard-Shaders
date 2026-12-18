// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The boss portal (V5 round 3, fork L2): `vfx_bossPortal_shader` (lit) and the cinematics'
// `IGC_BLB_vfx_bossPortal_shader` (unlit). A swirl noise, warped by its map and twisted by a
// second, by a mask and the scene's soft edge, reads the colour gradient; the colour is that
// gradient by the second noise's colour and a tint mask, recoloured as the skinned uber's and
// tinted for a hostile player. Its glow is the second noise's alpha, moved by the second
// distortion, lifting the swirl by the actor's value; the emissive mask takes it and the alpha.
// The UV pairs are packed from TEXCOORD9 (D4_VFX_PAIR_<role>, counted from TEXCOORD8). Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

#ifndef D4_VFX_PAIR_swirl
#define D4_VFX_PAIR_swirl 0
#endif
#ifndef D4_VFX_PAIR_glowMask
#define D4_VFX_PAIR_glowMask 0
#endif
#ifndef D4_VFX_PAIR_shade
#define D4_VFX_PAIR_shade 0
#endif

namespace diablo4::bossportal
{
/// The colour's gain over the gradient.
static const float kColorGain = 2.8;
/// The alpha's soft edge hardens by Alpha Soft To Hard Blend, twentyfold.
static const float kHardBlendScale = 20.0;

/// What the boss portal's forms share: the soft edge, the colour recoloured and tinted for a
/// hostile player, the glow before the emissive multiplier, and the emissive mask.
struct Front
{
    float soft;
    float3 albedo;
    float glow;
    float mask;
};

/// The map @p map's two first channels at @p uv, lifted by a half.
float2 warped(Texture2D<float4> map, float2 uv) { return sampleMap(map, uv).xy + 0.5; }

Front front(Interpolants i)
{
    float2 warp = warped(vfx::bossPortalWarpMap, vfxPair(i, D4_VFX_PAIR_distortion));
    float2 swirlUv = vfxPair(i, D4_VFX_PAIR_swirl);
    float twist = sampleMap(vfx::bossPortalSwirlMap, float2(1.0 - swirlUv.y, swirlUv.x)).x;
    float2 noiseUv = (mat(UVDistortionShapeStrength) * warp + vfxPair(i, D4_VFX_PAIR_noise1)) +
                     mat(UVDistortionShape2Strength) * twist;
    float noise = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noiseUv).x;
    float swirl = sampleMap(vfx::bossPortalSwirlMap, swirlUv).x * noise;
    float shape = sampleMap(vfx::bossPortalShapeMap, vfxPair(i, D4_VFX_PAIR_shape)).x;
    Front f;
    f.soft = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(AlphaSoftDistance));
    float3 values = VfxActorSkinned.values(i);
    float2 gradientUv = float2((shape * swirl) * f.soft, 1.0 - values.z);
    float mask = sampleMap(vfx::bossPortalColorMask, vfxPair(i, D4_VFX_PAIR_mask)).x;
    float tintMask = sampleMap(vfx::bossPortalTintMask, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    float3 gradient = sampleMapWith(vfx::colorMap, gradientSampler, gradientUv).xyz;
    float3 second = sampleMap(vfx::noiseMap2, vfxPair(i, D4_VFX_PAIR_noise2)).xyz;
    float3 tint = (mat(ColorTint).xyz - 1.0) * (tintMask * mask) + 1.0;
    float3 color = (((mask * shape) * kColorGain) * gradient * second) * tint;
    color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
    float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

    float2 glowUv = mat(UVDistortion1UVStrength) * warped(vfx::distortionMap2, vfxPair(i, D4_VFX_PAIR_distortion2)) +
                    vfxPair(i, D4_VFX_PAIR_noise2);
    float glowMask = sampleMap(vfx::bossPortalGlowMask, vfxPair(i, D4_VFX_PAIR_glowMask)).x;
    float lift = (sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, glowUv).w * (glowMask * 0.5 + 0.5)) *
                 mat(Noise2AlphaLerpToWhite);
    float pulse = ((f.soft * shape) * (lift + swirl)) * (1.0 - mat(Noise2AlphaLerpToWhite) * 0.5);
    float emissive = mat(EmissiveAddMultiplier) + saturate(pulse) * values.x;
    f.mask = sampleMap(vfx::bossPortalEmissiveMask, vfxPair(i, D4_VFX_PAIR_emissive)).x;
    f.glow = f.mask * emissive;
    f.albedo = vfxHostileTint(recolored);
    return f;
}

/// The alpha: the soft edge hardened, by the emissive mask.
float alpha(Front f) { return (1.0 - powExp2(1.0 - f.soft, mat(AlphaSoftToHardBlend) * kHardBlendScale)) * f.mask; }
} // namespace diablo4::bossportal

/// `IGC_BLB_vfx_bossPortal_shader`: the colour over the exposure where compensated, shaded by its
/// mask, lit by the glow; the effects' fog.
public struct VfxActorBossPortal : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        bossportal::Front f = bossportal::front(i);
        float3 color = matOn(ExposureCompensationEnabled) ? f.albedo / viewExposure() : f.albedo;
        color = color * sampleMap(vfx::bossPortalShadeMask, vfxPair(i, D4_VFX_PAIR_shade)).x;
        float emission = (f.glow * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
        return float4(VfxBlendFogPlain.apply(i, (scene::emissionScale() * emission) * color + color), bossportal::alpha(f));
    }
};

/// `vfx_bossPortal_shader`: the colour is the albedo, its glow over the exposure where compensated
/// the emission, the normal map on the mesh's tangent frame, Metalness and Roughness; lit per pixel
/// (pixellight::shade), then fogged with the volumes.
public struct VfxActorBossPortalLit : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        bossportal::Front f = bossportal::front(i);
        float glowExposed = f.glow * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        float3 albedo = saturate(f.albedo);
        float3 n = unpackNormal(sampleMap(normal, vfxPair(i, D4_VFX_PAIR_normal)).xy);
        float3 P = i.viewPosition();
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), normalize(-P), albedo,
                                                 saturate(mat(Metalness)), saturate(mat(Roughness)));
        float3 lit = pixellight::shade(px, albedo * emission, vfxNoiseSampler);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      bossportal::alpha(f));
    }
};
