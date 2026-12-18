// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The old particles (V5 round 2, fork D): `DEPRECATED_particle_*`'s colour-gradient forms
// (`_cGrad_aGrad`, `_aMask`, `_aMorphMask`, `_uvDist2x`, `_add_trans_cGrad`, its `_fresnel`) and
// `_add_depth`. Their colour is read along a gradient by their alpha, their light the vertex's.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_variants";

// The UV pairs are packed two to a TEXCOORD from 7 (D4_VFX_PAIR_<name>), the forward particle's
// values after them (D4_VFX_FRESNEL - 1); none of these programs reads a vertex fresnel.

/// Where the old particles keep what the forward particle's layout does not name.
public struct VfxLegacyLayout
{
    /// The particle's alpha over its life (COLOR1.w), which the alpha's power and gradient follow.
    [ForceInline] public static float particleAlpha(Interpolants i) { return i.color1().w; }
    /// The vertex's view normal (TEXCOORD2.xyz), unnormalised.
    [ForceInline] public static float3 viewNormal(Interpolants i) { return i.texcoord2().xyz; }
};

/// The depth gap the old particles' soft edge fades in over [inferred].
static const float kLegacySoftDistance = 0.33;
/// The most the vertex's glow brightens an old particle.
static const float kLegacyGlowMax = 1000.0;

/// The vertex's glow (the values' x), from 1 to kLegacyGlowMax.
float vfxLegacyGlow(Interpolants i) { return min(max(VfxParticleLayout.values(i).x, 1.0), kLegacyGlowMax); }

/// The power the shape is raised to: Alpha Dissolve Power Max where the particle's alpha is 0,
/// 1 where it is 1.
float vfxLegacyAlphaPower(Interpolants i)
{
    return (1.0 - mat(AlphaDissolvePowerMax)) * VfxLegacyLayout.particleAlpha(i) + mat(AlphaDissolvePowerMax);
}

/// The soft edge @p soft toward 1 by Alpha Soft To Hard Blend.
float vfxLegacyHardened(float soft) { return (1.0 - soft) * mat(AlphaSoftToHardBlend) + soft; }

/// The colour @p color tinted by the vertex's and its glow, over the view's exposure by Exposure
/// Compensation.
float3 vfxLegacyExposed(Interpolants i, float3 color)
{
    return ((color * i.color0().xyz) * vfxLegacyGlow(i)) / (viewExposure() * mat(ExposureCompensation));
}

/// The colour gradient (`89`) at U @p u, along the values' V.
float3 vfxLegacyGradient(Interpolants i, SamplerState gradient, float u)
{
    return sampleMapWith(vfx::gradientMap, gradient, float2(u, 1.0 - VfxParticleLayout.values(i).z)).xyz;
}

/// How an old particle lights its colour.
public interface IVfxLegacyShade
{
    static float3 shade(Interpolants i, float3 rgb);
}

/// Saturated where the vertex lit the particle (when kClamped), by the vertex's light, then
/// (when kFogged) through the fog and the vertex's fog volume.
public struct VfxLegacyShade<let kClamped : bool, let kFogged : bool> : IVfxLegacyShade
{
    public static float3 shade(Interpolants i, float3 rgb)
    {
        float3 c = rgb;
        if (kClamped && appearance::particleLit() > 0.5)
            c = saturate(c);
        c = c * VfxParticleLayout.vertexLight(i);
        if (kFogged)
            c = forward::foggedVolume(c, i.fog().x, VfxParticleLayout.fogDensity(i), i.viewPosition(),
                                      VfxParticleLayout.fogVolume(i));
        return c;
    }
};

/// `_cGrad_aGrad`: the alpha shape (`108`) read along the alpha gradient (`90`) by the particle's
/// alpha, the colour along the gradient between the two; a hardened soft edge.
public struct VfxLegacyGradientForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float shape = vfx::alphaShapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape), scene::mipBias() - 2.0).x;
        float along = sampleMapWith(vfx::alphaGradientMap, gradientSampler, float2(shape, 1.0 - VfxLegacyLayout.particleAlpha(i))).x;
        float3 color = vfxLegacyGradient(i, gradientSampler, (along - shape) * mat(ColorDissolveInfluence) + shape);
        float alpha = (along * i.color0().w) * vfxLegacyHardened(forward::softFade(gap, kLegacySoftDistance));
        return float4(VfxLegacyShade<true, true>.shade(i, vfxLegacyExposed(i, color)), alpha);
    }
};

/// `_add_trans_cGrad_fresnel`: the shape (on the albedo's texture) raised to the alpha's power,
/// by a fresnel of the view on the vertex's normal; the colour along the gradient by the shape,
/// brightened by the glow with no exposure; a hardened soft edge.
public struct VfxLegacyFresnelForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float facing = abs(dot(normalize(-i.viewPosition()), VfxLegacyLayout.viewNormal(i)));
        float shape = vfx::albedoShapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape), scene::mipBias() - 2.0).x;
        float fresnel = min(max(powExp2(facing, mat(FresnelPower)), 0.0), 1.0);
        float shaped = min(max(powExp2(shape, vfxLegacyAlphaPower(i)), 0.0), 1.0);
        float3 color = vfxLegacyGradient(i, vfxShapeSampler, shape);
        float alpha = ((fresnel * i.color0().w) * shaped) * vfxLegacyHardened(forward::softFade(gap, kLegacySoftDistance));
        float3 rgb = (color * i.color0().xyz) * vfxLegacyGlow(i);
        return float4(VfxLegacyShade<true, true>.shade(i, rgb), alpha);
    }
};

/// `_aMask`: the shape (`12`) under noise 2 by Alpha Noise Multiplier and noise 1, raised to the
/// alpha's power; the colour along the gradient between the two, the alpha by Alpha Brightness
/// and a soft edge over Alpha Soft Distance. Lit by the vertex, no fog.
public struct VfxLegacyMaskForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_noise2)).x;
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_noise1)).x;
        float noise = saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1);
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape), scene::mipBias() - 2.0).x;
        float shaped = saturate((mat(AlphaShapeNoiseMultiplier) * noise) * shape);
        float powered = saturate(powExp2(shaped, vfxLegacyAlphaPower(i)));
        float3 color = vfxLegacyGradient(i, vfxShapeSampler, (powered - shaped) * mat(ColorDissolveInfluence) + shaped);
        float alpha = (saturate(mat(AlphaBrightness) * powered) * i.color0().w) * forward::softFade(gap, mat(AlphaSoftDistance));
        return float4(VfxLegacyShade<true, false>.shade(i, vfxLegacyExposed(i, color)), alpha);
    }
};

/// `_uvDist2x`'s maps: its two alpha noises and its shape, which of the particle's alpha's
/// lanes (or its complement) its alpha gradient reads, and the depth gap its soft edge fades over.
public interface IVfxLegacyDistortedForm
{
    static float noise1(float2 uv);
    static float noise2(float2 uv);
    static float shape(float2 uv);
    static float gradientV(Interpolants i);
    static float softDistance();
}

/// `_uvDist2x` and `_noLight`: the noises on the shape's and the second alpha's textures, the
/// shape on the alpha shape's; the gradient by the particle's alpha.
public struct VfxLegacyFormUvDist2x : IVfxLegacyDistortedForm
{
    public static float noise1(float2 uv) { return sampleMapWith(vfx::alphaNoiseMap1, vfxNoiseSampler, uv).x; }
    public static float noise2(float2 uv) { return sampleMapWith(vfx::alphaNoiseMap2, vfxNoiseSampler, uv).x; }
    public static float shape(float2 uv) { return sampleMapWith(vfx::alphaShapeMap, vfxNoiseSampler, uv).x; }
    public static float gradientV(Interpolants i) { return VfxLegacyLayout.particleAlpha(i); }
    public static float softDistance() { return kLegacySoftDistance; }
};

/// `_aGrad_uvDist2xFogged`: noises 1 and 2 and the shape; the gradient by the particle's alpha's
/// complement, the soft edge over a gap of 1.
public struct VfxLegacyFormFogged : IVfxLegacyDistortedForm
{
    public static float noise1(float2 uv) { return sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, uv).x; }
    public static float noise2(float2 uv) { return sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, uv).x; }
    public static float shape(float2 uv) { return sampleMapWith(vfx::shapeMap, vfxNoiseSampler, uv).x; }
    public static float gradientV(Interpolants i) { return 1.0 - VfxLegacyLayout.particleAlpha(i); }
    public static float softDistance() { return 1.0; }
};

/// `_uvDist2x`: both distortion maps (`105`, `106`) by their U and V strengths and the vertex's,
/// moving F's noises and (by UV Distortion Shape Strength) its shape; the shape under the noises
/// read along the alpha gradient, the colour along the gradient between the two; a hardened soft
/// edge, the alpha by Alpha Brightness where kBrightened. Lit by S.
public struct VfxLegacyDistortedForward<F : IVfxLegacyDistortedForm, let kBrightened : bool, S : IVfxLegacyShade>
    : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 warp2 = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_distortion2)).xy);
        float2 warp1 = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_distortion)).xy);
        float2 offset = float2(mat(UVDistortion1UStrength) * warp1.x + mat(UVDistortion2UStrength) * warp2.x,
                               mat(UVDistortion1VStrength) * warp1.y + mat(UVDistortion2VStrength) * warp2.y) *
                        VfxParticleLayout.values(i).y;
        float noise2 = F.noise2(offset + vfxParticlePair(i, D4_VFX_PAIR_noise2));
        float noise1 = F.noise1(offset + vfxParticlePair(i, D4_VFX_PAIR_noise1));
        float shape = F.shape(offset * mat(UVDistortionShapeStrength) + vfxParticlePair(i, D4_VFX_PAIR_shape));
        float noise = saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1);
        float shaped = saturate((shape * mat(AlphaShapeNoiseMultiplier)) * noise);
        float along = sampleMapWith(vfx::alphaGradientMap, gradientSampler, float2(shaped, F.gradientV(i))).x;
        float3 color = vfxLegacyGradient(i, gradientSampler, (along - shaped) * mat(ColorDissolveInfluence) + shaped);
        float alpha = (along * i.color0().w) * vfxLegacyHardened(forward::softFade(gap, F.softDistance()));
        if (kBrightened)
            alpha = saturate(alpha * mat(AlphaBrightness));
        return float4(S.shade(i, vfxLegacyExposed(i, color)), alpha);
    }
};

/// `_aMorphMask`: the alpha shape (`108`) morphing into a second (`109`) and back on a sine of the
/// time, at a rate the particle's age sets between Alpha Morph Blend Time Min and Max; under
/// noise 2 by Alpha Noise Multiplier and noise 1, raised to the alpha's power. The colour along
/// the gradient by the shaped alpha, its glow over the exposure as the emission; a hardened soft
/// edge.
public struct VfxLegacyMorphForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float rate = min(max(mat(AlphaMorphBlendTimeMax) * VfxParticleVariantLayout.morphAge(i), mat(AlphaMorphBlendTimeMin)), 1.0);
        float blend = sin(rate * scene::time()) * 0.5 + 0.5;
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_noise2)).x;
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_noise1)).x;
        float noise = saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1);
        float bias = scene::mipBias() - 2.0;
        float to = vfx::morphShapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shapeAlt), bias).x;
        float from = vfx::alphaShapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape), bias).x;
        float shaped = saturate((mat(AlphaShapeNoiseMultiplier) * noise) * ((to - from) * blend + from));
        float powered = saturate(powExp2(shaped, vfxLegacyAlphaPower(i)));
        float alpha = (saturate(powered * mat(AlphaBrightness)) * i.color0().w) *
                      vfxLegacyHardened(forward::softFade(gap, kLegacySoftDistance));

        float3 color = vfxLegacyGradient(i, vfxShapeSampler, shaped);
        float emission = (1.0 / viewExposure()) * VfxParticleLayout.values(i).x;
        float3 tinted = color * i.color0().xyz;
        if (appearance::particleLit() > 0.5)
            tinted = saturate(tinted);
        float3 lit = (scene::emissionScale() * emission + VfxParticleLayout.vertexLight(i)) * tinted;
        return float4(forward::foggedVolume(lit, i.fog().x, VfxParticleLayout.fogDensity(i), i.viewPosition(),
                                            VfxParticleLayout.fogVolume(i)),
                      alpha);
    }
};

/// `_add_trans_cGrad`: the shape (on the albedo's texture) raised to the alpha's power; the
/// colour along the gradient by the shape, the uber's first dye; the forward particle's tail,
/// unlit.
public struct VfxLegacyAddForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float shape = vfx::albedoShapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape), scene::mipBias() - 2.0).x;
        float3 color = vfxLegacyGradient(i, vfxShapeSampler, shape);
        float3 base = vfxHostileTint(vfx::uberRecolorFirstDye((mat(ColorGlobalTint).xyz * i.color0().xyz) * color));
        return vfxParticleForwardTail<VfxParticleShadeUnlit>(i, base, saturate(powExp2(shape, vfxLegacyAlphaPower(i))), gap);
    }
};

/// `_add_depth`'s glow about the scene's surface: 4t(1-t)^2's scale, which peaks inside the
/// falloff.
static const float kDepthBumpScale = 4.0;

/// `_add_depth`: an additive glow where the effect nears the scene behind it, by its depth gap
/// as a share of the scene's depth (Depth Falloff Multiplier); its hotspot the shape (on the
/// albedo's texture) by the glow raised to Depth Hotspot Power. Over the exposure, by the vertex's
/// light; opaque alpha.
public struct VfxLegacyDepthForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float sceneZ = scene::viewZFromDepth(sampleMapWith(pass39, passSampler4, scene::screenFromPixel(i.position().xy)).x);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float t = saturate(saturate(gap * (1.0 / -sceneZ)) * mat(DepthFalloffMultiplier));
        float bump = saturate(((1.0 - t) * (1.0 - t)) * (t * kDepthBumpScale));
        float near = bump * bump;
        float glow = vfxLegacyGlow(i);
        float shape = vfx::albedoShapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape), scene::mipBias() - 2.0).x;
        float hotspot = powExp2(shape * glow, mat(DepthHotspotPower));
        float value = ((shape * ((mat(DepthIntensityOffset) + near) + glow) - hotspot) * near + hotspot) * i.color0().w;
        return float4(((value * i.color0().xyz) / viewExposure()) * VfxParticleLayout.vertexLight(i), 1.0);
    }
};
