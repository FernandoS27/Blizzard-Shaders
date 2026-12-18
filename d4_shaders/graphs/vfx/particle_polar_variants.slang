// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The forward polar particle's unlit variants (V5 round 2, fork E), on the forward polar form
// (graphs/vfx/particle_polar.slang): `vfx_particle_blend_uber_unlit_polar_chromaticAberration`,
// whose noises are read three times across the radius and turn its colour's hue as the spirit
// realm's do (graphs/vfx/particle_unique_unlit.slang), its colour read flat at its polar point;
// and `_polar_twoDissolve`, a second dissolve over the first. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_polar";
__include "graphs/vfx/particle_unique_unlit";

// The UV pairs are packed as the translator orders them by permutation (tools/d4_shaders_cfg.py),
// the aberration's (D4_VFX_PAIR_aberration) or the second dissolve's (D4_VFX_PAIR_dissolve2)
// among them; the corner sits before the values.

namespace diablo4::vfx
{
/// Two noises' three-tap sums multiplied: a third of each, folded by the game's compiler into
/// one constant.
static const float kAberrationNinth = kAberrationThirdFine * kAberrationThirdFine;

/// @p map's x at the polar point @p p and @p width either side of it along the radius.
float3 aberratedPolarRead(Texture2D<float4> map, SamplerState mapSampler, float2 p, float width)
{
    return float3(vfxPolarRead(map, mapSampler, float2(p.x + width, p.y)).x, vfxPolarRead(map, mapSampler, p).x,
                  vfxPolarRead(map, mapSampler, float2(p.x - width, p.y)).x);
}

/// A polar noise's three taps.
float3 aberratedPolarNoise<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float width, Texture2D<float4> map,
                                                       SamplerState mapSampler, int pair, float2 tiling, float strength)
{
    VfxParticlePolar p = VfxParticlePolar(i);
    return aberratedPolarRead(map, mapSampler, p.at<D>(vfxParticlePair(i, pair), tiling, offset, strength, false), width);
}

/// The colour at its polar point read flat (no seamless turns): the turns flipped from the
/// corner along U, the radius along V, or the gradient.
float4 polarFlatColor<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float2 gradient)
{
    VfxParticlePolar p = VfxParticlePolar(i);
    float2 pair = vfxParticlePair(i, D4_VFX_PAIR_color);
    // U is moved negated: the offset's move then subtracts from it as the game's program does.
    float2 moved = D.move(float2((p.corner.x - pair.x) + p.radius * mat(Color1VTiling), -((1.0 - p.corner.y) + pair.y)),
                          offset, mat(UVDistortionShapeStrength));
    float u = -moved.y - p.turns * mat(Color1UTiling);
    float2 uv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ? vfxGradientClamp(gradient)
                                                                        : float2(frac(u), frac(moved.x));
    return sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv);
}
} // namespace diablo4::vfx

/// The polar particle's aberrated noises, and what its programs do by them.
public interface IVfxAberratedPolarNoise : IVfxAberratedNoise
{
    /// Blue's tint before its turned hue (see vfx::aberratedTint).
    static bool blueTintFirst();
    /// The alpha the program writes, of the tail's @p alpha.
    static float written(float alpha);
}

/// Noise 1 (`97`) alone at its polar point, read with the shape's sampler as the polar noise 1
/// is; its taps averaged by a third, which the alpha reads as the polar noise 1.
public struct VfxAberratedPolarNoiseOne : IVfxAberratedPolarNoise
{
    public static VfxAberratedTaps sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float width = vfx::aberrationWidth<D>(i, offset);
        VfxAberratedTaps t;
        t.taps = vfx::aberratedPolarNoise<D>(i, offset, width, vfx::noiseMap1, vfxShapeSampler, D4_VFX_PAIR_noise1,
                                             float2(mat(Noise1VTiling), mat(Noise1UTiling)), mat(UVDistortionNoise1Strength));
        t.noise = float2(((t.taps.x + t.taps.y) + t.taps.z) * vfx::kAberrationThirdFine, 0.0);
        return t;
    }
    public static float shaped(float alpha1, float2 noise) { return VfxParticlePolarNoiseOne.shaped(alpha1, noise); }
    public static float alphaShape(float alpha1, float2 noise) { return VfxParticlePolarNoiseOne.alphaShape(alpha1, noise); }
    public static float3 hsv(float alpha1, float3 taps) { return rgbToHsv(taps); }
    public static bool blueTintFirst() { return false; }
    public static float written(float alpha) { return alpha; }
};

/// Noises 1 and 2 (`97`, `98`) at their polar points: the alpha's shape their sums' product by
/// a ninth and Alpha Noise Multiplier squared, the colour's taps their products by it. Its
/// program writes alpha 0 and tests 0 against the threshold [inferred: the source leaves the
/// alpha's noise term unset].
public struct VfxAberratedPolarNoiseTwo : IVfxAberratedPolarNoise
{
    public static VfxAberratedTaps sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float width = vfx::aberrationWidth<D>(i, offset);
        float3 taps1 = vfx::aberratedPolarNoise<D>(i, offset, width, vfx::noiseMap1, vfxNoiseSampler, D4_VFX_PAIR_noise1,
                                                   float2(mat(Noise1VTiling), mat(Noise1UTiling)),
                                                   mat(UVDistortionNoise1Strength));
        float3 taps2 = vfx::aberratedPolarNoise<D>(i, offset, width, vfx::noiseMap2, vfxNoiseSampler, D4_VFX_PAIR_noise2,
                                                   float2(mat(Noise2VTiling), mat(Noise2UTiling)),
                                                   mat(UVDistortionNoise2Strength));
        VfxAberratedTaps t;
        t.taps = saturate((taps1 * taps2) * mat(AlphaNoiseMultiplier));
        t.noise = float2((taps1.x + taps1.y) + taps1.z, (taps2.x + taps2.y) + taps2.z);
        return t;
    }
    public static float shaped(float alpha1, float2 noise)
    {
        float product = (mat(AlphaNoiseMultiplier) * mat(AlphaNoiseMultiplier)) * ((noise.y * vfx::kAberrationNinth) * noise.x);
        return saturate((alpha1 * saturate(product)) * mat(AlphaShapeNoiseMultiplier));
    }
    public static float alphaShape(float alpha1, float2 noise) { return 0.0; }
    public static float3 hsv(float alpha1, float3 taps) { return rgbToHsv(taps); }
    public static bool blueTintFirst() { return true; }
    public static float written(float alpha) { return 0.0; }
};

/// The polar particle with chromatic aberration: the forward polar form's alpha 1 and dissolve
/// under the aberrated noises N, its flat colour's hue turned by them, then the forward
/// particle's tail.
public struct VfxParticlePolarAberratedForward<D : IVfxParticleDistortion, N : IVfxAberratedPolarNoise> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 offset = D.offset(i);
        VfxAberratedTaps t = N.sample<D>(i, offset);
        float alpha1 = VfxParticleFormPolarForward.alpha1<D>(i, offset);
        float keep = VfxParticleFormPolarForward.keep<D>(i, offset);
        float shaped = N.shaped(alpha1, t.noise);
        float dyeT = shaped * keep;
        float2 gradient = float2((dyeT - shaped) * mat(ColorDissolveInfluence) + shaped, 1.0 - VfxParticleLayout.values(i).z);
        float4 color = vfx::polarFlatColor<D>(i, offset, gradient);
        float3 tinted = vfx::aberratedTint(i, N.hsv(alpha1, t.taps), color.xyz, N.blueTintFirst());
        float3 base = vfxHostileTint(vfx::uberRecolor(tinted, dyeT));
        float alpha = (N.alphaShape(alpha1, t.noise) * color.w) * keep;
        float4 c = vfxParticleForwardTail<VfxParticleShadeUnlit>(i, base, alpha, forward::depthGap(i.viewPosition().z, i.position().xy));
        return float4(c.xyz, N.written(c.w));
    }
};

// ---- `_polar_twoDissolve`.

/// The polar forward noise 1 under the forward particle's shape: read as the polar noise 1, its
/// shape by Shape Mask Color Gradient Influence.
public struct VfxParticlePolarNoiseOneShaped : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return VfxParticlePolarNoiseOne.sample<D>(i, offset);
    }
    public static float shaped(float alpha1, float2 noise) { return VfxParticleNoiseOne.shaped(alpha1, noise); }
    public static float alphaShape(float alpha1, float2 noise) { return VfxParticleNoiseOne.alphaShape(alpha1, noise); }
};

/// A second dissolve over the first, or none.
public interface IVfxPolarSecondDissolve
{
    /// Its keep, 0..1, @p gap the depth gap to the scene.
    static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float gap);
    /// @p value under the keep @p keep.
    static float kept(float value, float keep);
}

public struct VfxPolarSecondDissolveOff : IVfxPolarSecondDissolve
{
    public static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float gap) { return 1.0; }
    public static float kept(float value, float keep) { return value; }
};

/// The second dissolve (`98`) on its pair or polar point (Use Polar Dissolve) on the dissolve's
/// tiling: Alpha Dissolve 2, faded against the scene as the first is, against the map raised to
/// Alpha Dissolve 2 Power Max, sharpened by Alpha Dissolve Harshness 2.
public struct VfxPolarSecondDissolveOn : IVfxPolarSecondDissolve
{
    public static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float gap)
    {
        VfxParticlePolar p = VfxParticlePolar(i);
        float2 pair = vfxParticlePair(i, D4_VFX_PAIR_dissolve2);
        float2 at = p.at<D>(pair, float2(mat(DissolveMaskVTiling), mat(DissolveMaskUTiling)), offset,
                            mat(UVDistortionDissolve2Strength), false);
        float polar = vfxPolarRead(vfx::dissolveMap2, vfxShapeSampler, at).x;
        float plain = sampleMapWith(vfx::dissolveMap2, vfxNoiseSampler, D.move(pair, offset, mat(UVDistortionDissolve2Strength))).x;
        float amount = (matOn(UseAlpha2SoftDistance) ? forward::softFade(gap, mat(Alpha2SoftDistance)) : 1.0) * mat(AlphaDissolve2);
        float ramp = amount * (1.0 / mat(AlphaDissolveHarshness2) + 1.0) - 1.0;
        float value = matOn(UsePolarDissolve) ? polar : plain;
        return saturate(mat(AlphaDissolveHarshness2) * (ramp + saturate(powExp2(value, mat(AlphaDissolve2PowerMax)))));
    }
    public static float kept(float value, float keep) { return value * keep; }
};

/// The polar particle with two dissolves: the forward polar particle (graphs/vfx/particle_polar.slang)
/// whose colour's gradient and alpha the second dissolve X2 keeps after the first.
public struct VfxParticlePolarTwoDissolveForward<D : IVfxParticleDistortion, N : IVfxParticleNoise, X2 : IVfxPolarSecondDissolve>
    : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 noise = N.sample<D>(i, offset);
        float alpha1 = VfxParticleFormPolarForward.alpha1<D>(i, offset);
        float keep = VfxParticleFormPolarForward.keep<D>(i, offset);
        float keep2 = X2.keep<D>(i, offset, gap);
        float shaped = N.shaped(alpha1, noise);
        float dyeT = X2.kept(keep * shaped, keep2);
        float2 gradient = float2((dyeT - shaped) * mat(ColorDissolveInfluence) + shaped, 1.0 - VfxParticleLayout.values(i).z);
        float4 color = VfxParticleFormPolarForward.color<D>(i, offset, gradient);
        float3 tinted = (mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz;
        float3 base = vfxHostileTint(vfx::uberRecolor(tinted, dyeT));
        float alpha = X2.kept((N.alphaShape(alpha1, noise) * color.w) * keep, keep2);
        return vfxParticleForwardTail<VfxParticleShadeUnlit>(i, base, alpha, gap);
    }
};
