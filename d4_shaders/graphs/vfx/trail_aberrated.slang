// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The chromatic-aberration trail (V5 round 2, fork T2),
// `vfx_ropeOrTrail_blend_unique_unlit_noDOF_spiritRealm_chromaticAberration`: a VFX actor's
// colour (gradient or map, the vertex fresnel, the first dye, the damage ramp) and glow on a
// trail whose noises are read three times across U, the taps turning its colour's hue as the
// particle's do (graphs/vfx/particle_unique_unlit.slang). Its root is
// roots/vfx/particle_ps.slang; its vertex graph the lit trail's pairs under ActorFresnelAtUvs.
//
// The UV pairs are packed from TEXCOORD8 in the order the translator gives
// (tools/d4_shaders_cfg.py), the vertex fresnel after them (D4_VFX_FRESNEL: the colour's in x
// and y, the alpha's in z, the emissive's in w).

#include "prelude.slangh"

__include "graphs/vfx/actor";
__include "graphs/vfx/particle_unique_unlit";

namespace diablo4::vfx
{
/// The trail's colour @p color under the hue the aberrated taps turn (@p hsv), by Hue Offset:
/// the taps' value by the vertex's colour and the colour, then the turned hue's colour. The
/// particle's form (aberratedTint) adds the global tint.
float3 aberratedTrailTint(Interpolants i, float3 hsv, float3 color)
{
    float3 turned = hsvToRgb(float3(frac(mat(HueOffset) + hsv.x), hsv.y, 1.0));
    return ((hsv.z * i.color0().xyz) * color) * turned;
}
} // namespace diablo4::vfx

/// The trail's aberrated noises: the taps (VfxAberratedTaps: per tap, and noise 1 and 2 as
/// averaged by their Alpha Multiply), what the shape and the alpha take of them, and the
/// colour's taps.
public interface IVfxTrailAberratedNoise
{
    static VfxAberratedTaps sample(Interpolants i, float2 offset, float width);
    static float shape(VfxAberratedTaps t);
    /// The noise the alpha takes, lerped toward white.
    static float alpha(VfxAberratedTaps t);
    /// The colour's three taps: the shape by each tap, by Alpha Shape Noise Multiplier.
    static float3 colorTaps(float shape, VfxAberratedTaps t);
}

/// Noise 1 (`97`) alone, on a fused move by the distortion.
public struct VfxTrailAberratedNoiseOne : IVfxTrailAberratedNoise
{
    public static VfxAberratedTaps sample(Interpolants i, float2 offset, float width)
    {
        float2 uv = mad(offset, mat(UVDistortionNoise1Strength), vfxPair(i, D4_VFX_PAIR_noise1));
        VfxAberratedTaps t;
        t.taps = vfx::aberratedRead(vfx::noiseMap1, uv, width);
        t.noise = float2((((t.taps.x + t.taps.y) + t.taps.z) * vfx::kAberrationThird) * mat(Noise1AlphaMultiply), 0.0);
        return t;
    }
    public static float shape(VfxAberratedTaps t) { return saturate(t.noise.x); }
    public static float alpha(VfxAberratedTaps t) { return saturate(towardOne(t.noise.x, mat(Noise1AlphaLerpToWhite))); }
    public static float3 colorTaps(float shape, VfxAberratedTaps t)
    {
        return saturate((shape * t.taps) * mat(AlphaShapeNoiseMultiplier));
    }
};

/// Noises 1 and 2 (`97`, `98`), the larger of the two taken (as `_noiseAdditive`'s).
public struct VfxTrailAberratedNoiseTwo : IVfxTrailAberratedNoise
{
    public static VfxAberratedTaps sample(Interpolants i, float2 offset, float width)
    {
        float2 uv2 = mad(offset, mat(UVDistortionNoise2Strength), vfxPair(i, D4_VFX_PAIR_noise2));
        float2 uv1 = mad(offset, mat(UVDistortionNoise1Strength), vfxPair(i, D4_VFX_PAIR_noise1));
        float3 taps2 = vfx::aberratedRead(vfx::noiseMap2, uv2, width);
        float3 taps1 = vfx::aberratedRead(vfx::noiseMap1, uv1, width);
        VfxAberratedTaps t;
        t.taps = max(taps1, taps2);
        t.noise = float2((((taps1.x + taps1.y) + taps1.z) * vfx::kAberrationThird) * mat(Noise1AlphaMultiply),
                         (((taps2.x + taps2.y) + taps2.z) * vfx::kAberrationThird) * mat(Noise2AlphaMultiply));
        return t;
    }
    public static float shape(VfxAberratedTaps t) { return saturate(max(t.noise.x, t.noise.y)); }
    public static float alpha(VfxAberratedTaps t)
    {
        return saturate(max(towardOne(t.noise.x, mat(Noise1AlphaLerpToWhite)), towardOne(t.noise.y, mat(Noise2AlphaLerpToWhite))));
    }
    public static float3 colorTaps(float shape, VfxAberratedTaps t)
    {
        return saturate((mat(AlphaShapeNoiseMultiplier) * shape) * t.taps);
    }
};

/// The aberrated trail: two distortion maps; the noises N read three taps apart by the
/// aberration map (`107`); the actor blend's dissolve and shape; its colour from the map or
/// the clamped gradient (V by the colour mask), scaled by the vertex fresnel, its hue turned by
/// the taps, recoloured with the dye's first colour; the alpha by the fresnel, the exposure and
/// the scene's depth; the glow (`201`) by the emissive fresnel, then the fog.
public struct VfxTrailAberratedForward<N : IVfxTrailAberratedNoise> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float3 values = VfxRopeLayout.values(i);
        float2 offset = VfxDistortionTwoMaps.offset<VfxActorVertex>(i, values);
        float2 aberrationUv = VfxDistortionTwoMaps.move(vfxPair(i, D4_VFX_PAIR_aberration), offset,
                                                        mat(UVDistortionNoise1Strength) * 0.5);
        float width = sampleMapWith(vfx::aberrationMap, vfxNoiseSampler, aberrationUv).x * mat(ChromaticAberrationMul);
        VfxAberratedTaps t = N.sample(i, offset, width);

        float2 dissolveUv = VfxDistortionTwoMaps.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
        shapeUv = VfxDistortionTwoMaps.move(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(shape - kShapeCutoff);

        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * vfxBlendSoftness(gap), dissolveMap);
        float shaped = saturate((shape * N.shape(t)) * mat(AlphaShapeNoiseMultiplier));
        float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = VfxFormVertexAnim.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * ((shaped * dissolve - shaped) * mat(ColorDissolveInfluence) + shaped),
                                                  (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under));
        float2 colorUv = VfxDistortionTwoMaps.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        float3 tinted = vfx::aberratedTrailTint(i, rgbToHsv(N.colorTaps(shape, t)), color);
        float3 recolored = vfxHostileTint(vfx::uberRecolorFirstDye(tinted));

        float exposure = viewExposure();
        float alpha = (saturate((mat(AlphaShapeNoiseMultiplier) * shape) * N.alpha(t)) * dissolve) *
                      VfxFormVertexAnim.fresnelAlpha(vertexFresnel);
        alpha = saturate((alpha * forward::exposureAlpha(exposure)) * forward::softFade(gap, mat(AlphaSoftDistance)));
        alpha = forward::thresholded(saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w);

        float2 maskUv = VfxDistortionTwoMaps.move(vfxPair(i, D4_VFX_PAIR_mask), offset, mat(UVDistortionEmissiveMapStrength));
        float glow = vfxGlow(sampleMap(vfx::emissiveGlowMask, maskUv).x * values.x, VfxFormVertexAnim.fresnelEmissive(vertexFresnel));
        float3 rgb = recolored / exposure;
        float lift = mat(RemotePlayerAlphaFadeValue) * glow;
        float3 lit = ((rgb * lift) * scene::emissionScale()) + rgb;
        return float4(forward::fogged(lit, i.fog().x, VfxForwardLayout.fogDensity(i), i.viewPosition()),
                      alpha * mat(RemotePlayerAlphaFadeValue));
    }
};
