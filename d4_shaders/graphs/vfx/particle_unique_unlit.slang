// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Two unique unlit particles on the uber particle's programs (V5 round 2, fork E):
// `vfx_particle_unique_blend_lightning_noAA` and its forms, a bolt thrown about by the distortion
// map; and `vfx_particle_blend_unique_unlit_spiritRealm_chromaticAberration`, the forward
// particle whose noises are read three times across U and turn its colour's hue. The tail is
// the forward particle's (graphs/vfx/particle.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle";

// The UV pairs are packed from TEXCOORD7 in the order the translator gives
// (tools/d4_shaders_cfg.py): the lightning's distortion, bolt and dissolve; the spirit realm's
// distortion, noises, aberration (D4_VFX_PAIR_aberration), colour, shape and dissolve. The values
// follow them (D4_VFX_FRESNEL - 1).

namespace diablo4::vfx
{
/// The lightning's throw: twice the distortion map about its centre.
static const float kBoltSpan = 2.0;
/// A noise's three taps averaged: the spirit realm's one noise by a third to four places, two
/// noises (and the polar particle's one) to six.
static const float kAberrationThird = 0.3333;
static const float kAberrationThirdFine = 0.333333;

/// The aberration's width: the map (`107`) on its pair, moved by half noise 1's distortion
/// strength, by Chromatic Aberration Mul.
float aberrationWidth<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
{
    float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_aberration), offset, mat(UVDistortionNoise1Strength) * 0.5);
    return sampleMapWith(vfx::aberrationMap, vfxNoiseSampler, uv).x * mat(ChromaticAberrationMul);
}

/// @p map's x at @p uv and @p width either side of it along U.
float3 aberratedRead(Texture2D<float4> map, float2 uv, float width)
{
    return float3(sampleMapWith(map, vfxNoiseSampler, float2(uv.x + width, uv.y)).x,
                  sampleMapWith(map, vfxNoiseSampler, uv).x,
                  sampleMapWith(map, vfxNoiseSampler, float2(uv.x - width, uv.y)).x);
}

/// The colour @p color under the hue the aberrated noise turns, by Hue Offset: its value by the
/// vertex's colour and the colour, then the turned hue's colour and the tint (@p blueTintFirst:
/// blue's last two swapped, as some of the game's programs have them).
float3 aberratedTint(Interpolants i, float3 hsv, float3 color, bool blueTintFirst)
{
    float3 turned = hsvToRgb(float3(frac(mat(HueOffset) + hsv.x), hsv.y, 1.0));
    float3 tint = mat(ColorGlobalTint).xyz;
    float3 c0 = i.color0().xyz;
    float blue = (hsv.z * c0.z) * color.z;
    return float3((((hsv.z * c0.x) * color.x) * turned.x) * tint.x, (((hsv.z * c0.y) * color.y) * turned.y) * tint.y,
                  blueTintFirst ? (blue * tint.z) * turned.z : (blue * turned.z) * tint.z);
}
} // namespace diablo4::vfx

/// The lightning: its bolt (`108`) read off its pair, thrown about by the distortion map (`105`,
/// about its centre, by the vertex's strength); dissolved, its colour from its gradient (`89`)
/// along the bolt by Alpha Scalar, recoloured, then the forward particle's tail.
public struct VfxParticleLightningForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float keep = VfxParticleDissolveOn.keep<VfxParticleDistortionOff>(i, float2(0.0, 0.0), gap);
        float3 values = VfxParticleLayout.values(i);
        float2 thrown = (sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_distortion)).xy -
                         0.5) * values.y + 0.5;
        float2 pair = vfxParticlePair(i, D4_VFX_PAIR_bolt);
        float bolt = sampleMap(vfx::boltMap, float2((pair.x - 1.0) + thrown.x * vfx::kBoltSpan,
                                                    (pair.y - 1.0) + thrown.y * vfx::kBoltSpan)).x * keep;
        float along = saturate(bolt * mat(AlphaScalar));
        float4 color = sampleMapWith(vfx::gradientMap, gradientSampler, float2(along, 1.0 - values.z));
        float3 tinted = (mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz;
        return vfxParticleForwardTail<VfxParticleShadeUnlit>(i, vfxHostileTint(vfx::uberRecolor(tinted, along)), saturate(bolt),
                                                            gap);
    }
};

/// A noise read three times across U, the chromatic aberration's width apart.
public struct VfxAberratedTaps
{
    /// At U plus the width, at the UV, and at U less it.
    public float3 taps;
    /// Noise 1 (x) and 2 (y) as the alpha reads them.
    public float2 noise;
};

/// The aberrated noises: what the alpha reads of them, as the forward particle's noises do, and
/// the colour's HSV they turn its hue by.
public interface IVfxAberratedNoise
{
    /// The taps, vfx::aberrationWidth apart; with no noise, no width is read.
    static VfxAberratedTaps sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset);
    static float shaped(float alpha1, float2 noise);
    static float alphaShape(float alpha1, float2 noise);
    /// The HSV of the taps, or (no noise) of the shape's @p alpha1 with no hue.
    static float3 hsv(float alpha1, float3 taps);
}

public struct VfxAberratedNoiseNone : IVfxAberratedNoise
{
    public static VfxAberratedTaps sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        VfxAberratedTaps t;
        t.taps = float3(0.0, 0.0, 0.0);
        t.noise = float2(0.0, 0.0);
        return t;
    }
    public static float shaped(float alpha1, float2 noise) { return alpha1; }
    public static float alphaShape(float alpha1, float2 noise) { return alpha1; }
    public static float3 hsv(float alpha1, float3 taps) { return float3(0.0, rgbToHsv(float3(alpha1, alpha1, alpha1)).yz); }
};

/// Noise 1 (`97`) alone, its taps averaged by a third (kFine: to six places) for the alpha, which
/// reads it as the forward particle's noise 1 does.
public struct VfxAberratedNoiseOne<let kFine : bool> : IVfxAberratedNoise
{
    public static VfxAberratedTaps sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float width = vfx::aberrationWidth<D>(i, offset);
        float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
        VfxAberratedTaps t;
        t.taps = vfx::aberratedRead(vfx::noiseMap1, uv, width);
        t.noise = float2(((t.taps.x + t.taps.y) + t.taps.z) * (kFine ? vfx::kAberrationThirdFine : vfx::kAberrationThird), 0.0);
        return t;
    }
    public static float shaped(float alpha1, float2 noise) { return VfxParticleNoiseOne.shaped(alpha1, noise); }
    public static float alphaShape(float alpha1, float2 noise) { return VfxParticleNoiseOne.alphaShape(alpha1, noise); }
    public static float3 hsv(float alpha1, float3 taps) { return rgbToHsv(taps); }
};

/// Noises 1 and 2 (`97`, `98`), each tap's average by Alpha Noise Multiplier, multiplied; the
/// colour's taps are the two noises' products by it.
public struct VfxAberratedNoiseTwo : IVfxAberratedNoise
{
    public static VfxAberratedTaps sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float width = vfx::aberrationWidth<D>(i, offset);
        float2 uv1 = D.move(vfxParticlePair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
        float2 uv2 = D.move(vfxParticlePair(i, D4_VFX_PAIR_noise2), offset, mat(UVDistortionNoise2Strength));
        float3 taps1 = vfx::aberratedRead(vfx::noiseMap1, uv1, width);
        float3 taps2 = vfx::aberratedRead(vfx::noiseMap2, uv2, width);
        VfxAberratedTaps t;
        t.taps = saturate((taps1 * taps2) * mat(AlphaNoiseMultiplier));
        t.noise = float2((((taps1.x + taps1.y) + taps1.z) * vfx::kAberrationThirdFine) * mat(AlphaNoiseMultiplier),
                         (((taps2.x + taps2.y) + taps2.z) * vfx::kAberrationThirdFine) * mat(AlphaNoiseMultiplier));
        return t;
    }
    public static float shaped(float alpha1, float2 noise)
    {
        return vfxParticleShaped(alpha1, mat(AlphaShapeNoiseMultiplier) * saturate(noise.x * noise.y));
    }
    public static float alphaShape(float alpha1, float2 noise)
    {
        float white1 = towardOne(noise.x, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise.y, mat(Noise2AlphaLerpToWhite));
        return saturate((saturate(white1 * white2) * alpha1) * mat(AlphaShapeNoiseMultiplier));
    }
    public static float3 hsv(float alpha1, float3 taps) { return rgbToHsv(taps); }
};

/// The spirit realm's particle: the forward particle (no fresnel) over the aberrated noises N,
/// its colour's hue turned by them.
public struct VfxParticleSpiritRealmForward<D : IVfxParticleDistortion, N : IVfxAberratedNoise> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        VfxAberratedTaps t = N.sample<D>(i, offset);
        float2 shapeUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_shape), offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        float alpha1 = matOn(Alpha1Inverse) ? 1.0 - shape : shape;
        portableClip(alpha1 - kShapeCutoff);

        float keep = VfxParticleDissolveOn.keep<D>(i, offset, gap);
        float shaped = N.shaped(alpha1, t.noise);
        float dyeT = shaped * keep;
        float2 colorUv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                             vfxGradientClamp(float2(VfxParticleDissolveOn.gradientU(shaped, dyeT), 1.0 - VfxParticleLayout.values(i).z)) :
                             D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv);
        float3 tinted = vfx::aberratedTint(i, N.hsv(alpha1, t.taps), color.xyz, true);
        float3 base = vfxHostileTint(vfx::uberRecolor(tinted, dyeT));

        float alpha = (N.alphaShape(alpha1, t.noise) * color.w) * keep;
        return vfxParticleForwardTail<VfxParticleShadeUnlit>(i, base, alpha, gap);
    }
};
