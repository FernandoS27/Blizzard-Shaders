// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The old uber particles (V5 round 2, fork D): `DEPRECATED_particle_blend_uber_unlit_moon`,
// `_lit_moon` and `_lit_color_alpha_noise1_dissolve`, the forward particle's maps, recolour and
// tail (graphs/vfx/particle.slang) with each map's UV clamped by its own switches, no cut on the
// shape, and every map but the damage ramp read through one sampler (vfxNoiseSampler). Also the
// unlit light with no fog `_add_uber_unfogged` runs V3's graph under.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_legacy";

// The UV pairs are packed two to a TEXCOORD from 7 in each permutation's order
// (D4_VFX_PAIR_<name>), the values after them (D4_VFX_FRESNEL - 1).

/// The UV pair @p pairIndex, each lane clamped to 0..1 where its switch (@p clampU, @p clampV) is on.
float2 vfxParticleClampedPair(Interpolants i, int pairIndex, bool clampU, bool clampV)
{
    float2 uv = vfxParticlePair(i, pairIndex);
    return float2(clampU ? saturate(uv.x) : uv.x, clampV ? saturate(uv.y) : uv.y);
}

/// The noises of the old uber particles, their UVs clamped by Noise U and V Clamped and moved
/// by UV Distortion Noise Strength.
public interface IVfxClampedNoise
{
    /// The noise the shape is shaped by (x), and the alpha's, lerped toward white (y).
    static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset);
}

/// Noise @p map at UV pair @p pairIndex clamped by its switches (@p clampU, @p clampV), moved.
float vfxClampedNoise<D : IVfxParticleDistortion>(Interpolants i, float2 offset, Texture2D<float4> map, int pairIndex,
                                                  bool clampU, bool clampV)
{
    float2 uv = vfxParticleClampedPair(i, pairIndex, clampU, clampV);
    return sampleMapWith(map, vfxNoiseSampler, D.move(uv, offset, mat(UVDistortionNoiseStrength))).x;
}

/// Noise 1 (`97`) at its clamped, moved UV.
float vfxClampedNoise1<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
{
    return vfxClampedNoise<D>(i, offset, vfx::noiseMap1, D4_VFX_PAIR_noise1, matOn(Noise1UClamped), matOn(Noise1VClamped));
}

/// Noise 1 alone.
public struct VfxClampedNoiseOne : IVfxClampedNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float noise1 = vfxClampedNoise1<D>(i, offset);
        return float2(noise1, towardOne(noise1, mat(Noise1AlphaLerpToWhite)));
    }
};

/// Noise 1 by Alpha Noise Multiplier (`_lit_color_alpha_noise1_dissolve`).
public struct VfxClampedNoiseOneScaled : IVfxClampedNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float noise1 = vfxClampedNoise1<D>(i, offset);
        return float2(saturate(noise1 * mat(AlphaNoiseMultiplier)),
                      saturate(towardOne(noise1, mat(Noise1AlphaLerpToWhite)) * mat(AlphaNoiseMultiplier)));
    }
};

/// Noise 2 (`98`) by Alpha Noise Multiplier, then by noise 1.
public struct VfxClampedNoiseTwo : IVfxClampedNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float noise2 = vfxClampedNoise<D>(i, offset, vfx::noiseMap2, D4_VFX_PAIR_noise2, matOn(Noise2UClamped),
                                          matOn(Noise2VClamped));
        float noise1 = vfxClampedNoise1<D>(i, offset);
        float white = (towardOne(noise2, mat(Noise2AlphaLerpToWhite)) * mat(AlphaNoiseMultiplier)) *
                      towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        return float2(saturate((mat(AlphaNoiseMultiplier) * noise2) * noise1), saturate(white));
    }
};

/// The alpha the particle's own dissolve keeps of @p shaped: raised to Alpha Dissolve Power Max,
/// less the particle's alpha's complement.
float vfxParticleAlphaDissolved(Interpolants i, float shaped)
{
    return saturate((VfxLegacyLayout.particleAlpha(i) - 1.0) + powExp2(shaped, mat(AlphaDissolvePowerMax)));
}

/// Where the moon's colour gradient reads along the shaped alpha: toward its dissolved form, or
/// (the distorted permutations) toward 0, by Color Dissolve Influence.
public interface IVfxMoonGradient
{
    /// The gradient's U from the shape under the noise, @p raw, and @p shaped, its saturation.
    static float gradientU(Interpolants i, float raw, float shaped);
}

public struct VfxMoonGradientDissolved : IVfxMoonGradient
{
    public static float gradientU(Interpolants i, float raw, float shaped)
    {
        return (vfxParticleAlphaDissolved(i, raw) - shaped) * mat(ColorDissolveInfluence) + shaped;
    }
};

public struct VfxMoonGradientFaded : IVfxMoonGradient
{
    public static float gradientU(Interpolants i, float raw, float shaped) { return shaped - shaped * mat(ColorDissolveInfluence); }
};

/// The moon's fresnel: the view off the vertex's normal raised to Fresnel Power and scaled by
/// Fresnel Slope; its back faces facing away unless Fresnel Double Sided.
float vfxParticleMoonFresnel(Interpolants i)
{
    float facing = dot(normalize(normalize(-i.viewPosition())), normalize(VfxLegacyLayout.viewNormal(i)));
    float back = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
    float rim = (1.0 - facing) - (abs(facing) - facing) * back;
    return saturate(powExp2(rim, mat(FresnelPower)) * mat(FresnelSlope));
}

/// The moon's emission: Emissive by Emissive Multiplier, with no vertex glow.
public struct VfxParticleEmissionFixed : IVfxParticleEmission
{
    public static float emission(Interpolants i, float glow) { return mat(Emissive) * mat(EmissiveMultiplier); }
};

/// The unlit particle's light (VfxParticleShadeUnlit) with the emission E, through the fog where
/// kFogged (`_add_uber_unfogged` draws over it).
public struct VfxParticleShadeUnlitWith<E : IVfxParticleEmission, let kFogged : bool> : IVfxParticleShade
{
    public static float3 shade(Interpolants i, float3 color, float alpha, float exposure)
    {
        float3 rgb = matOn(ExposureCompensationEnabled) ? color / exposure : color;
        rgb = vfxParticleWater(rgb, alpha);
        float emission = E.emission(i, 0.0) * mat(RemotePlayerAlphaFadeValue);
        float3 lit = (scene::emissionScale() * emission + VfxParticleLayout.vertexLight(i)) * rgb;
        if (kFogged)
            lit = forward::fogged(lit, i.fog().x, VfxParticleLayout.fogDensity(i), i.viewPosition());
        return lit;
    }
};

/// `_moon`: the shape (`12`, a mask where Use Shape Mask) under the noise N and Alpha
/// Shape-Noise Multiplier; the colour from its map or along a gradient G picks; the uber's first
/// dye. The alpha the particle's dissolve keeps of the shape under the noise lerped toward white,
/// by Alpha Brightness, by the fresnel where Alpha Fresnel No Static; lit by S.
public struct VfxParticleMoonForward<D : IVfxParticleDistortion, N : IVfxClampedNoise, G : IVfxMoonGradient,
                                     S : IVfxParticleShade> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 noise = N.sample<D>(i, offset);
        float2 shapeUv = vfxParticleClampedPair(i, D4_VFX_PAIR_shape, matOn(Alpha1UClamped), matOn(Alpha1VClamped));
        float shape = vfx::shapeMap.SampleBias(vfxNoiseSampler, D.move(shapeUv, offset, mat(UVDistortionShapeStrength)),
                                               scene::mipBias() - 2.0).x;
        float mask = matOn(ZSwitchUseShapeMask) ? shape : 1.0;
        float raw = (mat(AlphaShapeNoiseMultiplier) * noise.x) * mask;
        float shaped = saturate(raw);
        float2 colorUv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                             vfxGradientClamp(float2(G.gradientU(i, raw, shaped), 1.0 - VfxParticleLayout.values(i).z)) :
                             D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv);
        float3 base = vfxHostileTint(vfx::uberRecolorFirstDye((mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz));

        float keep = vfxParticleAlphaDissolved(i, saturate((noise.y * mask) * mat(AlphaShapeNoiseMultiplier)));
        float alpha = saturate(mat(AlphaBrightness) * keep);
        alpha = matOn(ZSwitchAlphaFresnelNoStatic) ? alpha * vfxParticleMoonFresnel(i) : alpha;
        return vfxParticleForwardTail<S>(i, base, alpha * color.w, gap);
    }
};

/// `_lit_color_alpha_noise1_dissolve`: the shape (`12`) under the noise N, dissolved (`94`); the
/// colour from its map or along a gradient between the shaped alpha and its dissolved form, the
/// uber's first dye; the dissolve's keep first in the alpha. Lit by S.
public struct VfxParticleClampedDissolveForward<N : IVfxClampedNoise, S : IVfxParticleShade> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 none = float2(0.0, 0.0);
        float keep = VfxParticleDissolveOn.keep<VfxParticleDistortionOff>(i, none, gap);
        float2 noise = N.sample<VfxParticleDistortionOff>(i, none);
        float2 shapeUv = vfxParticleClampedPair(i, D4_VFX_PAIR_shape, matOn(Alpha1UClamped), matOn(Alpha1VClamped));
        float shape = vfx::shapeMap.SampleBias(vfxNoiseSampler, shapeUv, scene::mipBias() - 2.0).x;
        float shaped = saturate((mat(AlphaShapeNoiseMultiplier) * noise.x) * shape);
        float dyeT = shaped * keep;
        float2 colorUv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                             vfxGradientClamp(float2(VfxParticleDissolveOn.gradientU(shaped, dyeT), 1.0 - VfxParticleLayout.values(i).z)) :
                             vfxParticlePair(i, D4_VFX_PAIR_color);
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv);
        float3 base = vfxHostileTint(vfx::uberRecolorFirstDye((mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz));

        float alphaShape = saturate((noise.y * shape) * mat(AlphaShapeNoiseMultiplier));
        return vfxParticleForwardTail<S>(i, base, (keep * color.w) * alphaShape, gap);
    }
};
