// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Unique forward particles (V5 round 2, fork U): `vfx_particle_blend_unique_simpleCandle`, a flame
// moved by two distortions under a mask and glowing by its colour's brightness;
// `particle_blend_rainSimple_distanceMult`; and `vfx_particle_blend_fullscreen_lowHealth`, a
// screen of noises read about its centre that beats. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_flipbook";
__include "graphs/vfx/particle_gbuffer";
__include "graphs/vfx/particle_moon";

// The UV pairs are packed from TEXCOORD7 in the order the translator gives
// (tools/d4_shaders_cfg.py): the candle's two distortions (D4_VFX_PAIR_distortion2), its mask
// (D4_VFX_PAIR_mask), noise 1, colour and shape; the others the forward particle's. The values
// follow them (D4_VFX_FRESNEL - 1).

/// The candle's distortion: the first and second maps (`105`, `106`) by their U and V strengths
/// summed, by the vertex's strength, under the mask (`107`).
public struct VfxParticleDistortionMasked : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i)
    {
        float2 uv1 = vfxParticleClampedPair(i, D4_VFX_PAIR_distortion, matOn(UVdistortion1UClamped), matOn(UVdistortion1VClamped));
        float2 uv2 = vfxParticleClampedPair(i, D4_VFX_PAIR_distortion2, matOn(UVdistortion2UClamped), matOn(UVdistortion2VClamped));
        float2 second = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, uv2).xy);
        float2 first = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, uv1).xy);
        float2 sum = float2(mat(UVDistortion1UStrength) * first.x + mat(UVDistortion2UStrength) * second.x,
                            mat(UVDistortion1VStrength) * first.y + mat(UVDistortion2VStrength) * second.y);
        float mask = sampleMap(vfx::distortionMask, vfxParticlePair(i, D4_VFX_PAIR_mask)).x;
        return (sum * VfxParticleLayout.values(i).y) * mask;
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// The emission a graph works out itself (its @p glow), by Emissive Multiplier.
public struct VfxParticleEmissionGlow : IVfxParticleEmission
{
    public static float emission(Interpolants i, float glow) { return glow * mat(EmissiveMultiplier); }
};

/// The unlit particle's light (VfxParticleShadeUnlit) with the emission E of the graph's glow.
public struct VfxParticleShadeUnlitGlow<E : IVfxParticleEmission> : IVfxParticleShade
{
    public static float3 shade(Interpolants i, float3 color, float alpha, float exposure) { return lit(i, color, alpha, exposure, 0.0); }

    /// The light with the graph's @p glow for E.
    public static float3 lit(Interpolants i, float3 color, float alpha, float exposure, float glow)
    {
        float3 rgb = matOn(ExposureCompensationEnabled) ? color / exposure : color;
        rgb = vfxParticleWater(rgb, alpha);
        float emission = E.emission(i, glow) * mat(RemotePlayerAlphaFadeValue);
        float3 lit = (scene::emissionScale() * emission + VfxParticleLayout.vertexLight(i)) * rgb;
        return forward::fogged(lit, i.fog().x, VfxParticleLayout.fogDensity(i), i.viewPosition());
    }
};

/// The forward tail (vfxParticleForwardTail, whose alpha it keeps) lit by
/// VfxParticleShadeUnlitGlow<E> with the graph's @p glow.
float4 vfxParticleUnlitGlowTail<E : IVfxParticleEmission>(Interpolants i, float3 base, float alpha, float gap, float glow)
{
    float faded = vfxParticleForwardTail<VfxParticleShadeUnlit>(i, base, alpha, gap).w;
    return float4(VfxParticleShadeUnlitGlow<E>.lit(i, base, alpha, viewExposure(), glow), faded);
}

/// The candle: the forward particle's shape (cut where empty) under noise N, moved by the
/// distortion D (VfxParticleDistortionMasked); its colour from its map alone, its dye along the shaped alpha; no dissolve
/// or fresnel. It glows by its alpha, the vertex's glow and its colour's brightness.
public struct VfxParticleCandleForward<D : IVfxParticleDistortion, N : IVfxParticleNoise> : IVfxForwardGraph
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

        float2 colorUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv);
        float3 base = vfx::uberFinish(i, color.xyz, N.shaped(alpha1, noise));
        float alpha = N.alphaShape(alpha1, noise) * color.w;
        float brightness = sqrt((color.x * color.x + color.y * color.y) + color.z * color.z);
        float glow = (alpha * VfxParticleLayout.values(i).x) * brightness;
        return vfxParticleUnlitGlowTail<VfxParticleEmissionGlow>(i, base, alpha, gap, glow);
    }
};

/// `particle_blend_rainSimple_distanceMult`: its shape (no cut) dissolved by Alpha Dissolve, its
/// colour from its map or a gradient along it, recoloured; the dyed shape is its alpha, kept to
/// Near Mask Opacity up close and whole past the near mask; lit by S.
public struct VfxParticleRainForward<S : IVfxParticleShade> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_dissolve)).x;
        float keep = saturate(toSigned(mat(AlphaDissolve)) + saturate(dissolve));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape), scene::mipBias() - 2.0).x;
        float dyeT = shape * keep;
        float2 colorUv = vfx::uberColorUv(VfxParticleDissolveOn.gradientU(shape, dyeT), VfxParticleLayout.values(i).z,
                                          vfxParticlePair(i, D4_VFX_PAIR_color));
        float3 base = vfx::uberFinish(i, sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv).xyz, dyeT);
        float near = vfxParticleNearMask(i) * (1.0 - mat(NearMaskOpacity)) + mat(NearMaskOpacity);
        return vfxParticleForwardTail<S>(i, base, near * dyeT, gap);
    }
};

/// The low-health screen's noises: noise 1 (`97`) about the centre of its UV pair, its radius
/// along U and its turns along V, each scrolled by Polar UVs Noise U and V Scroll Speed and tiled
/// by Layer 1 U and V Scale; where kTwo, noise 2 (`98`) about its own pair's centre the same way
/// by its speeds and Layer 2 scales, its radius by Death Screen Layer 2 Scale and its angle in
/// half turns by half that. Both are read with noise 1's gradients, and by Alpha Noise
/// Multiplier multiplied as the baked uber's are (VfxParticleNoiseProduct).
public struct VfxParticleNoiseScreen<let kTwo : bool> : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float time = scene::time();
        float2 c1 = toSigned(vfxParticlePair(i, D4_VFX_PAIR_noise1));
        float2 polar = float2(sqrt(c1.x * c1.x + c1.y * c1.y), angleTurns(c1.y, c1.x));
        float2 uv1 = float2((mat(PolarUVsNoiseUScrollSpeed) * time + polar.x) * mat(Layer1UScale) + polar.x,
                            (polar.y + time * mat(PolarUVSNoiseVScrollSpeed)) * mat(Layer1VScale) + polar.y);
        float noise1 = vfxPolarReadAt(vfx::noiseMap1, vfxNoiseSampler, polar, D.move(uv1, offset, mat(UVDistortionNoise1Strength))).x;
        if (!kTwo)
            return float2(noise1, 0.0);
        float2 c2 = toSigned(vfxParticlePair(i, D4_VFX_PAIR_noise2));
        float radius2 = sqrt(c2.x * c2.x + c2.y * c2.y) * mat(DeathScreenLayer2Scale);
        float turns2 = (mat(DeathScreenLayer2Scale) * 0.5) * (atan2(c2.y, c2.x) * kInvPi) + 0.5;
        float2 uv2 = float2((mat(PolarUVSNoise2UScrollSpeed) * time + radius2) * mat(Layer2UScale) + radius2,
                            (turns2 + time * mat(PolarUVSNoise2VScrollSpeed)) * mat(Layer2VScale) + turns2);
        float noise2 = vfxPolarReadAt(vfx::noiseMap2, vfxNoiseSampler, polar, D.move(uv2, offset, mat(UVDistortionNoise2Strength))).x;
        return float2(noise1, noise2);
    }
    public static float shaped(float alpha1, float2 noise)
    {
        return kTwo ? VfxParticleNoiseProduct.shaped(alpha1, noise) : saturate((alpha1 * noise.x) * mat(AlphaShapeNoiseMultiplier));
    }
    public static float alphaShape(float alpha1, float2 noise)
    {
        return kTwo ? VfxParticleNoiseProduct.alphaShape(alpha1, noise) :
                      saturate((towardOne(noise.x, mat(Noise1AlphaLerpToWhite)) * alpha1) * mat(AlphaShapeNoiseMultiplier));
    }
};

/// The heartbeat's two beats over each period of 1 / Time Mul [inferred]: each a pulse
/// (|t rate + start|, sharpened where it runs below zero) whose dip raised to
/// kHeartbeatDipPower beats; the first weighs kHeartbeatFirstWeight of the second.
static const float kHeartbeatFirstRate = 1.9;
static const float kHeartbeatFirstStart = -0.9;
static const float kHeartbeatFirstSharpness = 2.68;
static const float kHeartbeatFirstWeight = 0.77;
static const float kHeartbeatSecondRate = 1.17;
static const float kHeartbeatSecondStart = -0.175;
static const float kHeartbeatSecondSharpness = 4.0;
static const float kHeartbeatDipPower = 4.0;

/// A heartbeat's pulse at @p at: its distance from the beat, sharpened on the beat's near side.
float vfxHeartbeatPulse(float at, float sharpness) { return (max(-(at * abs(at)), 0.0) * sharpness + 1.0) * abs(at); }

/// The heartbeat now, 0 between beats and up to 1 on one.
float vfxHeartbeat()
{
    float t = frac(scene::time() * mat(TimeMul));
    float first = vfxHeartbeatPulse(mad(t, kHeartbeatFirstRate, kHeartbeatFirstStart), kHeartbeatFirstSharpness);
    float second = vfxHeartbeatPulse(mad(t, kHeartbeatSecondRate, kHeartbeatSecondStart), kHeartbeatSecondSharpness);
    return powExp2(max(1.0 - second, 0.0), kHeartbeatDipPower) +
           powExp2(max(1.0 - first, 0.0), kHeartbeatDipPower) * kHeartbeatFirstWeight;
}

/// `vfx_particle_blend_fullscreen_lowHealth`: the forward particle's shape (cut where empty)
/// under the screen's noises N, moved by the distortion D; dissolved, its colour from its map or a
/// gradient along the dyed alpha, the dye ramp's first colour. Its alpha keeps the dissolve as
/// read through its own sampler; by brightness and the exposure's alpha with no soft edge, beating
/// between Hearthbeat Alpha Min and Min plus Ampl where Hearthbeat Alpha Mul; unlit and unfogged.
public struct VfxParticleLowHealthForward<D : IVfxParticleDistortion, N : IVfxParticleNoise> : IVfxForwardGraph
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

        float shaped = N.shaped(alpha1, noise);
        float dyeT = shaped * VfxParticleDissolveOn.keep<D>(i, offset, gap);
        float2 mapUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler,
                                     vfx::uberColorUv(VfxParticleDissolveOn.gradientU(shaped, dyeT), VfxParticleLayout.values(i).z, mapUv));
        float3 base = vfxHostileTint(vfx::uberRecolorFirstDye((mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz));

        float2 dissolveUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float keep = vfx::uberDissolve(forward::uberDissolveAmount(VfxParticleLayout.dissolveAmount(i), gap),
                                       sampleMapWith(vfx::dissolveMap, dissolveSampler, dissolveUv).x);
        float alpha = (keep * color.w) * N.alphaShape(alpha1, noise);
        float exposure = viewExposure();
        float faded = vfxParticleExposedAlpha(i, alpha, exposure);
        faded = matOn(HearthbeatAlphaMul) ? mad(vfxHeartbeat(), mat(HearthbeatAlphaAmpl), mat(HearthbeatAlphaMin)) * faded : faded;
        return float4(VfxParticleShadeUnlitWith<VfxParticleEmissionPlain, false>.shade(i, base, alpha, exposure), faded);
    }
};
