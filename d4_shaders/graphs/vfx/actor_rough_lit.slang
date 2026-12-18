// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The rough lit forms (V5 round 3, fork L5): `vfx_actor_tornado_projectile` and
// `vfx_maskedNoise_vertAnim`. Recoloured as the skinned uber's and lit as vfxBlendLit lights it,
// but on a fully rough dielectric whose program folds Roughness 1 into the lights (roughlight) and
// whose water darkens the albedo alone; their alpha the uber's tail (Alpha Soft Distance, the
// fade-out, Druid Human Form Alpha, the exposure's alpha, the test). The tornado: two noises on
// uv0's map transforms ramp through three colours, an emissive mask over them; its alpha a rim on
// the normal map, by the noise along the depth from the bounds' top and the side fade
// (graphs/vertex/vfx/actor_effects.slang's VfxTornadoFadeRaw). The masked noise: two noises, one
// pushed by a distortion, under a mask, read along the colour map. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

namespace diablo4::tornado
{
/// The map transforms of noise 1, noise 2 and the emissive mask, on uv0.
static const int kNoise1Transform = 1;
static const int kNoise2Transform = 2;
static const int kMaskTransform = 5;
/// The noises' product is raised this far before the ramp.
static const float kRampGain = 1.2;
/// The vertex's dissolve value lifts the noise along the depth up to this many times over.
static const float kDepthLift = 19.0;

/// uv0 @p uv through map transform @p k, its v skewed along its u by @p skew.
float2 skewed(int k, float2 uv, float skew)
{
    float2 t = uvTransform(k, uv);
    return float2(t.x, t.y + skew * t.x);
}

/// The ramp at @p value: Ramp Color 1 to 2 up to Ramp Color 2 Pos, then to Ramp Color 3,
/// smoothstepped.
float4 ramp(float value)
{
    float pos = mat(RampColor2Pos);
    float4 low = (mat(RampColor2) - mat(RampColor1)) * smoothCurve(saturate(value / pos)) + mat(RampColor1);
    return smoothCurve(saturate((value - pos) / (1.0 - pos))) * (mat(RampColor3) - low) + low;
}
} // namespace diablo4::tornado

/// The rough lit forms' alpha: @p body, by the vertex alpha where Use Vertex Alpha says, softened
/// where it meets the scene (inverted by Invert Soft Alpha) and faded out past Alpha Soft Fade Out
/// Distance where asked; by Alpha Brightness Global and Druid Human Form Alpha, the vertex fade and
/// the alpha of the view's @p exposure; cut under Alpha Test Threshold, faded for a remote player.
float vfxRoughLitAlpha(Interpolants i, float body, float exposure)
{
    float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
    float soft = forward::softFade(gap, mat(AlphaSoftDistance));
    float alpha = (matOn(UseVertexAlpha) ? body * i.color0().w : body) * (matOn(InvertSoftAlpha) ? 1.0 - soft : soft);
    alpha = matOn(UseAlphaSoftFadeOutDistance) ? (1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance))) * alpha : alpha;
    alpha = saturate((saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha) * i.color1().x) *
                     forward::exposureAlpha(exposure));
    return ((alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha) * mat(RemotePlayerAlphaFadeValue);
}

/// The rough lit forms' colour: @p recolored tinted for a hostile player and wet by Helltide's
/// water (darker by @p body), a fully rough dielectric of unit normal @p N lit by roughlight (its
/// cubes through @p cubeSampler), glowing by @p glow (vfxBlendLit's emission); fogged with the
/// volumes.
float3 vfxRoughLitColor(Interpolants i, float3 recolored, float body, float glow, float exposure, float3 N,
                        SamplerState cubeSampler)
{
    float glowExposed = glow * mat(EmissiveMultiplier);
    float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) * mat(RemotePlayerAlphaFadeValue);
    float3 tinted = vfxHostileTint(recolored);
    float3 sea = scene::helltideWaterColor();
    float3 albedo = saturate(matOn(RecolorForHelltideWater) ? ((sea - tinted) + (sea * vfx::kWaterDarken) * body) * vfxWet() + tinted
                                                            : tinted);
    float3 P = i.viewPosition();
    pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, 0.0, 1.0);
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    float3 lit = roughlight::shade(px, albedo, albedo * emission, cubeSampler, epsilon);
    // The fog volumes' far depth shares the exposure's sampler.
    return forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                  exposureSampler);
}

/// What the tornado's vertex program leaves past the pairs: uv0, and at TEXCOORD13 the depth from
/// the bounds' top (x) and the side fade (y).
public struct VfxTornadoLayout
{
    [ForceInline] public static float2 uv0(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float depth(Interpolants i) { return i.texcoord13().x; }
    [ForceInline] public static float side(Interpolants i) { return i.texcoord13().y; }
};

/// The tornado: the ramp's colour toward Emissive Color by the mask, by the vertex colour where
/// Use Vertex Color says; a rim between the fresnel bounds on the view normal, its y by the
/// vertex's red, weighed by the ramp's alpha.
public struct VfxTornado : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 uv0 = VfxTornadoLayout.uv0(i);
        float noise = saturate(
            sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, tornado::skewed(tornado::kNoise1Transform, uv0, mat(Noise1SkewVCoord))).x *
            sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, uvTransform(tornado::kNoise2Transform, uv0)).x);
        float value = noise * tornado::kRampGain;
        float4 ramp = tornado::ramp(value);
        float mask = sampleMap(emissiveMaskMap, tornado::skewed(tornado::kMaskTransform, uv0, mat(Emissive1SkewVCoord))).x;
        float3 color = (mat(EmissiveColor).xyz - ramp.xyz) * mask * mat(EmissiveColorContribution) + ramp.xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float3 P = i.viewPosition();
        float3 tangentNormal = unpackNormal(sampleMap(vfx::normalMap, vfxPair(i, D4_VFX_PAIR_normal)).xy);
        float3 viewNormal = tangentToView(tangentNormal, i);
        float3 bent = normalize(float3(viewNormal.x, viewNormal.y * i.color0().x, viewNormal.z));
        float inner = powExp2(abs(dot(normalize(-P), bent)), mat(FresnelPowerLowBound));
        float rim = saturate((1.0 - powExp2(1.0 - inner, mat(FresnelPowerHighBound))) * ramp.w);
        float lift = clamp(VfxLayout.dissolveAmount(i), 0.0, 1.0) * tornado::kDepthLift + 1.0;
        float alongDepth = saturate((value * VfxTornadoLayout.depth(i)) * lift);

        float body = (((i.color0().w * VfxTornadoLayout.side(i)) * VfxLayout.dissolveAmount(i)) * rim) * alongDepth;
        float exposure = viewExposure();
        float3 N = VfxLitFacingTwoSided.turn(normalize(tangentToView(vfxNormalIntensity(tangentNormal), i)), i);
        return float4(vfxRoughLitColor(i, recolored, body, body * mask, exposure, N, vfxNoiseSampler),
                      vfxRoughLitAlpha(i, body, exposure));
    }
};

/// The masked noise's sets: the distortion, noise 1, noise 2 and the mask.
public struct VfxMaskedNoiseUvs
{
    float2 distortion, noise1, noise2, mask;
    [ForceInline] __init(Interpolants i)
    {
        distortion = vfxPair(i, D4_VFX_PAIR_distortion);
        noise1 = vfxPair(i, D4_VFX_PAIR_noise1);
        noise2 = vfxPair(i, D4_VFX_PAIR_noise2);
        mask = vfxPair(i, D4_VFX_PAIR_mask);
    }
};

/// The masked noise: noise 1 less half of noise 2 (pushed by the distortion map, by the vertex's
/// dissolve value), under the mask; the colour map read along it at the actor's gradient V. It
/// glows by the actor's emissive scale; on the mesh's normal.
public struct VfxMaskedNoise : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxMaskedNoiseUvs uv = VfxMaskedNoiseUvs(i);
        float3 values = VfxActorSkinned.values(i);
        float push = (sampleMap(vfx::distortionMap1, uv.distortion).x - 0.5) * VfxLayout.dissolveAmount(i);
        float noise2 = sampleMap(vfx::noiseMap2, uv.noise2 + push).x * 0.5;
        float shaped = sampleMap(vfx::alphaNoiseMap1, uv.mask).x * (sampleMap(vfx::noiseMap1, uv.noise1).x - noise2);
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, float2(shaped, 1.0 - values.z)).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float exposure = viewExposure();
        return float4(vfxRoughLitColor(i, recolored, shaped, values.x * shaped, exposure, normalize(i.viewNormal()), passSampler3),
                      vfxRoughLitAlpha(i, shaped, exposure));
    }
};
