// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX uber's forward particle (V3): `vfx_particle_blend_uber_unlit` and `_lit` with their
// siblings, one graph over the permutation's switches (distortion, noises, dissolve) and its
// light. Its root is roots/vfx/particle_ps.slang; its tail nodes/vfx/forward.slang.

#include "prelude.slangh"

// The UV sets are packed two to a TEXCOORD from 7, in the order distortion, noise 1, noise 2,
// colour, shape, dissolve (each where the permutation has it; D4_VFX_PAIR_<name>). The values
// sit in the TEXCOORD after them, the vertex fresnel in the next (D4_VFX_FRESNEL).

/// The forward particle's UV pair @p pairIndex.
[ForceInline]
float2 vfxParticlePair(Interpolants i, int pairIndex) { return vfxPackedPair(i, 7, pairIndex); }

/// Where the forward particle keeps the rest of what its vertex program wrote.
public struct VfxParticleLayout
{
    /// The emissive glow (x), the distortion's strength (y), the colour gradient's V (z).
    [ForceInline] public static float3 values(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL - 1).xyz; }
    [ForceInline] public static float fresnel(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL).x; }
    [ForceInline] public static float dissolveAmount(Interpolants i) { return i.texcoord2().w; }
    /// The light the vertex gathered, the emission adds to.
    [ForceInline] public static float3 vertexLight(Interpolants i) { return i.texcoord4().xyz; }
    /// A lit particle's fog volume: its in-scatter (xyz) and transmittance (w).
    [ForceInline] public static float4 fogVolume(Interpolants i) { return i.texcoord5(); }
    /// A lit particle's light from behind, which its translucency lets through.
    [ForceInline] public static float3 backLight(Interpolants i) { return i.texcoord6().xyz; }
    [ForceInline] public static float fogDensity(Interpolants i) { return i.texcoord15().x; }
};

/// The UV distortion (`105`): the map's offset by U and V strengths and the vertex's strength.
public interface IVfxParticleDistortion
{
    static float2 offset(Interpolants i);
    static float2 move(float2 uv, float2 offset, float strength);
}

public struct VfxParticleDistortionOff : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i) { return float2(0.0, 0.0); }
    public static float2 move(float2 uv, float2 offset, float strength) { return uv; }
};

public struct VfxParticleDistortionMapped : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i)
    {
        float2 uv = vfxParticlePair(i, D4_VFX_PAIR_distortion);
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, uv).xy);
        float strength = VfxParticleLayout.values(i).y;
        return float2((mat(UVDistortion1UStrength) * strength) * mapped.x, (mat(UVDistortion1VStrength) * strength) * mapped.y);
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// The alpha noises: none, noise 1 (`97`), or noise 1 and 2 (`98`) blended by Noise Uber
/// Blend Mode. Each map is read through its Inverse.
public interface IVfxParticleNoise
{
    /// Noise 1 (x) and 2 (y), 0 where the permutation lacks them.
    static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset);
    /// The shape's alpha @p alpha1 under the noise, by Shape Mask Color Gradient Influence.
    static float shaped(float alpha1, float2 noise);
    /// The alpha's shape: @p alpha1 under the noise lerped toward white.
    static float alphaShape(float alpha1, float2 noise);
}

float vfxParticleNoise1<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
{
    float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    float noise = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, uv).x;
    return matOn(Noise1Inverse) ? 1.0 - noise : noise;
}

/// @p alpha1 under the shape's noise @p shapeNoise.
float vfxParticleShaped(float alpha1, float shapeNoise)
{
    return saturate((alpha1 * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
}

public struct VfxParticleNoiseNone : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset) { return float2(0.0, 0.0); }
    public static float shaped(float alpha1, float2 noise) { return alpha1; }
    public static float alphaShape(float alpha1, float2 noise) { return alpha1; }
};

public struct VfxParticleNoiseOne : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return float2(vfxParticleNoise1<D>(i, offset), 0.0);
    }
    public static float shaped(float alpha1, float2 noise)
    {
        return vfxParticleShaped(alpha1, noise.x * mat(AlphaShapeNoiseMultiplier));
    }
    public static float alphaShape(float alpha1, float2 noise)
    {
        float white1 = towardOne(noise.x, mat(Noise1AlphaLerpToWhite));
        return saturate((white1 * alpha1) * mat(AlphaShapeNoiseMultiplier));
    }
};

public struct VfxParticleNoiseTwo : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_noise2), offset, mat(UVDistortionNoise2Strength));
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, uv).x;
        return float2(vfxParticleNoise1<D>(i, offset), matOn(Noise2Inverse) ? 1.0 - noise2 : noise2);
    }
    public static float shaped(float alpha1, float2 noise)
    {
        return vfxParticleShaped(alpha1, mat(AlphaShapeNoiseMultiplier) * saturate(vfxNoiseBlend(noise.x, noise.y)));
    }
    public static float alphaShape(float alpha1, float2 noise)
    {
        float white1 = towardOne(noise.x, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise.y, mat(Noise2AlphaLerpToWhite));
        return saturate((saturate(vfxNoiseBlend(white1, white2)) * alpha1) * mat(AlphaShapeNoiseMultiplier));
    }
};

/// The dissolve (`94`): what it keeps of the alpha, and how far it moves the colour gradient.
public interface IVfxParticleDissolve
{
    /// The keep, 0..1, at depth gap @p gap (1 without a dissolve).
    static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float gap);
    /// The colour gradient's U: the shaped alpha @p shaped toward @p dyeT, its dissolved form.
    static float gradientU(float shaped, float dyeT);
}

public struct VfxParticleDissolveOff : IVfxParticleDissolve
{
    public static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float gap) { return 1.0; }
    public static float gradientU(float shaped, float dyeT) { return shaped; }
};

public struct VfxParticleDissolveOn : IVfxParticleDissolve
{
    public static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float gap)
    {
        float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float value = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv).x;
        return vfx::uberDissolve(forward::uberDissolveAmount(VfxParticleLayout.dissolveAmount(i), gap), value);
    }
    public static float gradientU(float shaped, float dyeT) { return (dyeT - shaped) * mat(ColorDissolveInfluence) + shaped; }
};

/// Helltide's water over @p color, deeper where the alpha @p alpha is.
float3 vfxParticleWater(float3 color, float alpha)
{
    float3 sea = scene::helltideWaterColor();
    return matOn(RecolorForHelltideWater) ? (((sea * vfx::kWaterDarken) * alpha + sea) - color) * vfxWet() + color : color;
}

/// The particle's light: unlit, its emission over the vertex's light; or lit (`_lit`), with its
/// translucency letting the light from behind through and the vertex's fog volume.
public interface IVfxParticleShade
{
    /// The colour laid over the scene, from the tinted colour @p color, the alpha @p alpha
    /// before its brightness and the view's @p exposure.
    static float3 shade(Interpolants i, float3 color, float alpha, float exposure);
}

public struct VfxParticleShadeUnlit : IVfxParticleShade
{
    public static float3 shade(Interpolants i, float3 color, float alpha, float exposure)
    {
        float3 rgb = matOn(ExposureCompensationEnabled) ? color / exposure : color;
        rgb = vfxParticleWater(rgb, alpha);
        float emission = (mat(EmissiveMultiplier) * VfxParticleLayout.values(i).x) * mat(RemotePlayerAlphaFadeValue);
        float3 lit = (scene::emissionScale() * emission + VfxParticleLayout.vertexLight(i)) * rgb;
        return forward::fogged(lit, i.fog().x, VfxParticleLayout.fogDensity(i), i.viewPosition());
    }
};

public struct VfxParticleShadeLit : IVfxParticleShade
{
    public static float3 shade(Interpolants i, float3 color, float alpha, float exposure)
    {
        // Where the vertex lit the particle (appearance::particleLit), the exposure's
        // compensation moves from the colour to the emission, and the colour and translucency
        // are saturated.
        bool clamped = appearance::particleLit() > 0.5;
        float onColor = clamped ? 0.0 : 1.0;
        bool compensated = matOn(ExposureCompensationEnabled);
        float3 rgb = compensated ? (color / exposure - color) * onColor + color : color;
        rgb = vfxParticleWater(rgb, alpha);
        float emission = mat(EmissiveMultiplier) * VfxParticleLayout.values(i).x;
        float unexposedEmission = emission / exposure;
        emission = compensated ? (emission - unexposedEmission) * onColor + unexposedEmission : emission;
        emission = emission * mat(RemotePlayerAlphaFadeValue);
        float3 translucent = rgb * mat(ParticleTranslucencyColor).xyz;
        if (clamped)
        {
            rgb = saturate(rgb);
            translucent = saturate(translucent);
        }
        float3 lit = (scene::emissionScale() * emission + VfxParticleLayout.vertexLight(i)) * rgb +
                     max(VfxParticleLayout.backLight(i), 0.0) * translucent;
        return forward::foggedVolume(lit, i.fog().x, VfxParticleLayout.fogDensity(i), i.viewPosition(),
                                     VfxParticleLayout.fogVolume(i));
    }
};

/// The forward particles' tail: the alpha @p alpha by brightness and the vertex's, faded against
/// the scene at depth gap @p gap, by the exposure's alpha and a threshold; the colour @p base lit
/// by S.
float4 vfxParticleForwardTail<S : IVfxParticleShade>(Interpolants i, float3 base, float alpha, float gap)
{
    float exposure = viewExposure();
    float faded = saturate(mat(AlphaBrightnessGlobal) * alpha) * i.color0().w;
    faded = faded * forward::softFade(gap, mat(AlphaSoftDistance));
    faded = matOn(UseAlphaSoftFadeOutDistance) ? faded * (1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance))) :
                                                 faded;
    faded = forward::thresholded(saturate(faded * forward::exposureAlpha(exposure)));
    return float4(S.shade(i, base, alpha, exposure), faded * mat(RemotePlayerAlphaFadeValue));
}

/// The forward particle: a shape (`12`, clipped where empty) under the noises, a colour from its
/// map or a gradient along the shaped alpha, the uber's recolour, a soft edge against the scene,
/// the exposure's alpha and a threshold, then its light and the fog.
public struct VfxParticleForward<D : IVfxParticleDistortion, N : IVfxParticleNoise, X : IVfxParticleDissolve,
                                 S : IVfxParticleShade> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 noise = N.sample<D>(i, offset);
        float2 shapeUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_shape), offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        float alpha1 = matOn(Alpha1Inverse) ? 1.0 - shape : shape;
        portableClip(alpha1 - kShapeCutoff);

        float keep = X.keep<D>(i, offset, gap);
        float shaped = N.shaped(alpha1, noise);
        float dyeT = shaped * keep;
        float2 colorUv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                             vfxGradientClamp(float2(X.gradientU(shaped, dyeT), 1.0 - VfxParticleLayout.values(i).z)) :
                             D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv);
        float3 tinted = (mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz;
        float3 base = vfxHostileTint(vfx::uberRecolor(tinted, dyeT));

        float method = mat(ZSwitchParticleFresnelAlphaMethod);
        float fresnel = method == FresnelMethod.None ? 1.0 : (method == FresnelMethod.Fresnel ? VfxParticleLayout.fresnel(i) : 0.0);
        float alpha = ((N.alphaShape(alpha1, noise) * color.w) * keep) * fresnel;
        return vfxParticleForwardTail<S>(i, base, alpha, gap);
    }
};
