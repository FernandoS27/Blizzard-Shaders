// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The old decal particles (V7), `decalParticle_*`: unlit decals from before the uber, a colour along
// a gradient or a map over the exposure, their glow a plain scale. Their root is
// roots/vfx/decal_ps.slang's `vfx_decal_forward_ended`.

#include "prelude.slangh"

__include "graphs/vfx/decal";
__include "graphs/vfx/decal_unique";

/// An old particle's glow scales its colour, held to at least 1.
static const float kDecalGlowMax = 1000.0;

/// The colour @p color by the decal's and its glow, over @p exposure.
float3 vfxDecalParticleColor(float3 color, float exposure)
{
    return ((color * decal::color()) * clamp(decal::glow(), 1.0, kDecalGlowMax)) / exposure;
}

/// The exposure as Exposure Compensation scales it, or (`_noLight`) as it is.
public interface IVfxDecalExposure
{
    static float exposure();
}

public struct VfxDecalExposureCompensated : IVfxDecalExposure
{
    public static float exposure() { return viewExposure() * mat(ExposureCompensation); }
};

public struct VfxDecalExposurePlain : IVfxDecalExposure
{
    public static float exposure() { return viewExposure(); }
};

/// The colour along the gradient (`89`) at @p u; V by the decal.
float3 vfxDecalParticleGradient(float u)
{
    return sampleMapWith(vfx::gradientMap, vfxShapeSampler, float2(u, 1.0 - decal::gradientV())).xyz;
}

/// The power the dissolve raises an alpha to: from Alpha Dissolve Power Max to 1.
float vfxDecalParticlePower()
{
    return (1.0 - mat(AlphaDissolvePowerMax)) * decal::dissolveAmount() + mat(AlphaDissolvePowerMax);
}

/// The two noises multiplied, by Alpha Noise Multiplier.
float vfxDecalParticleNoise(float second, float first) { return saturate((second * mat(AlphaNoiseMultiplier)) * first); }

/// `decalParticle_add`: the colour map under a shape and a dissolve, on the navmesh alone.
public struct VfxDecalParticleAdd : IVfxDecalForwardGraph
{
    public static float4 evaluate(DecalPixel p, Interpolants i)
    {
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, p.uv(D4_VFX_PAIR_dissolve)).x;
        float dissolve = saturate(vfxDecalSoftened(dissolveMap) * 2.0);
        float shape = sampleMapWith(vfx::alphaShapeMap, vfxShapeSampler, p.uv(D4_VFX_PAIR_shape)).x;
        float3 color = sampleMap(albedo, p.uv(D4_VFX_PAIR_color)).xyz;
        float navmesh = navmeshMap.Sample(passSampler1, scene::navmeshUv(p.world.xy)).x;
        return float4(vfxDecalParticleColor(color, VfxDecalExposureCompensated.exposure()),
                      (((decal::alpha() * decal::endFade(p)) * dissolve) * shape) * navmesh);
    }
};

/// `decalParticle_blend_am2x_cGrad_aMorphMask`: the shape (`108`) morphing into a second (`109`) and
/// back on a sine of the time, at a rate the decal sets between Alpha Morph Blend Time Min and Max;
/// the colour by the shaped alpha.
public struct VfxDecalParticleMorph<E : IVfxDecalExposure> : IVfxDecalForwardGraph
{
    public static float4 evaluate(DecalPixel p, Interpolants i)
    {
        float noise2 = sampleMapWith(vfx::alphaNoiseMap2, vfxNoiseSampler, p.uv(D4_VFX_PAIR_noise2)).x;
        float noise1 = sampleMapWith(vfx::alphaNoiseMap1, vfxNoiseSampler, p.uv(D4_VFX_PAIR_noise1)).x;
        float bias = scene::mipBias() - 2.0;
        float to = vfx::morphShapeMap.SampleBias(vfxShapeSampler, p.uv(D4_VFX_PAIR_shapeAlt), bias).x;
        float from = vfx::alphaShapeMap.SampleBias(vfxShapeSampler, p.uv(D4_VFX_PAIR_shape), bias).x;
        float rate = min(max(mat(AlphaMorphBlendTimeMax) * decal::seed(), mat(AlphaMorphBlendTimeMin)), 1.0);
        float blend = sin(rate * scene::time()) * 0.5 + 0.5;
        float shaped = saturate((mat(AlphaShapeNoiseMultiplier) * vfxDecalParticleNoise(noise2, noise1)) *
                                ((to - from) * blend + from));
        float powered = saturate(powExp2(shaped, vfxDecalParticlePower()));
        float3 color = vfxDecalParticleGradient((powered - shaped) * mat(ColorDissolveInfluence) + shaped);
        return float4(vfxDecalParticleColor(color, E.exposure()), ((decal::alpha() * decal::endFade(p)) * powered) * mat(AlphaBrightness));
    }
};

/// `decalParticle_blend_am2x_cGrad_uvDist_aMask`: a mask by two noises, all moved by the distortion;
/// the colour by the masked noise, which the dissolve raises for the alpha.
public struct VfxDecalParticleMasked : IVfxDecalForwardGraph
{
    public static float4 evaluate(DecalPixel p, Interpolants i)
    {
        VfxDecalMapsDriven<false> at = VfxDecalMapsDriven<false>(p);
        float noise2 = sampleMapWith(vfx::alphaNoiseMap2, vfxNoiseSampler, at.uv(D4_VFX_PAIR_noise2, 1.0)).x;
        float noise1 = sampleMapWith(vfx::alphaNoiseMap1, vfxNoiseSampler, at.uv(D4_VFX_PAIR_noise1, 1.0)).x;
        float2 maskUv = at.uv(D4_VFX_PAIR_shape, mat(UVDistortionShapeStrength));
        float mask = vfx::alphaShapeMap.SampleBias(vfxNoiseSampler, maskUv, scene::mipBias() - 2.0).x;
        float shaped = (mat(AlphaShapeNoiseMultiplier) * vfxDecalParticleNoise(noise2, noise1)) * mask;
        float alpha = saturate(powExp2(shaped * mat(AlphaBrightness), vfxDecalParticlePower()));
        return float4(vfxDecalParticleColor(vfxDecalParticleGradient(shaped), VfxDecalExposureCompensated.exposure()),
                      (decal::alpha() * decal::endFade(p)) * alpha);
    }
};

/// The uber's noises (N) and its shape, each read inverted where its switch says.
public struct VfxDecalNoiseInverted<N : IVfxDecalNoise> : IVfxDecalNoise
{
    public static const bool kTwo = N.kTwo;
    public static float2 sample<A : IVfxDecalMaps>(A at)
    {
        float2 noise = N.sample(at);
        return float2(matOn(Noise1Inverse) ? 1.0 - noise.x : noise.x, matOn(Noise2Inverse) ? 1.0 - noise.y : noise.y);
    }
    public static float even(float2 noise) { return N.even(noise); }
    public static float whitened(float2 noise) { return N.whitened(noise); }
};

public struct VfxDecalShapeInverted : IVfxDecalShape
{
    public static float sample<A : IVfxDecalMaps>(A at)
    {
        float shape = vfxDecalShapeMap(at);
        shape = matOn(Alpha1Inverse) ? 1.0 - shape : shape;
        portableClip(shape - kShapeCutoff);
        return shape;
    }
    public static float gradient(float shape, float noise) { return VfxDecalShapeCut.gradient(shape, noise); }
    public static float alpha<A : IVfxDecalMaps>(A at, float whitened)
    {
        return saturate((sample(at) * whitened) * mat(AlphaShapeNoiseMultiplier));
    }
};

/// `decalParticle_blend_uber`: the uber's colour and alpha without a glow, by Alpha Brightness too.
public struct VfxDecalParticleUber<A : IVfxDecalMaps, N : IVfxDecalNoise> : IVfxDecalForwardGraph
{
    public static float4 evaluate(DecalPixel p, Interpolants i)
    {
        A at = A(p);
        float2 dissolveUv = at.uv(D4_VFX_PAIR_dissolve, mat(UVDistortionDissolveStrength));
        float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        float keep = vfx::uberDissolve(decal::dissolveAmount(), dissolve);
        float4 painted = VfxDecalColorMapped.paint<A, VfxDecalNoiseInverted<N>, VfxDecalShapeInverted>(at, keep);
        float alpha = saturate(saturate((keep * painted.w) * mat(AlphaBrightness)) * mat(AlphaBrightnessGlobal));
        alpha = vfxDecalExposed(decal::onNavmesh(p, alpha));
        float kept = (alpha * decal::endFade(p)) * (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0);
        return float4(vfxDecalUniqueColor(painted.xyz) / viewExposure(), kept * mat(RemotePlayerAlphaFadeValue));
    }
};
