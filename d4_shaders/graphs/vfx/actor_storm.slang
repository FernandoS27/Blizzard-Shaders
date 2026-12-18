// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_andariel_stormDamage` (V5 round 3, fork L4): the forward uber on a skinned actor's values
// with its two noises read along a flow map (`88`) as the lit `_flowMap` particle reads them
// (graphs/vfx/particle_variants.slang), a sphere about the mesh's origin cutting the shape, the
// colour from the gradient alone; lit per pixel on the face's own normal by the simple light
// without shadow maps, its local lights soft (graphs/vfx/actor_blend_simple_unshadowed.slang),
// over the draw's SH ambient of a dielectric; then the fog volumes. Its `_power` form: unlit, on
// its instance's values, the shape read across the sphere. The UV pairs are packed from
// TEXCOORD9 (D4_VFX_PAIR_<role>). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_simple_unshadowed";
__include "graphs/vfx/particle_variants";

// The flow map's pair.
#ifndef D4_VFX_PAIR_flow
#define D4_VFX_PAIR_flow 0
#endif

/// The storm's own interpolant: the mesh's point, about its origin.
struct VfxStormLayout
{
    [ForceInline] static float3 meshPoint(Interpolants i) { return i.texcoord7().xyz; }
    /// The power's values, flat [inferred: its instance's].
    [ForceInline] static float3 powerValues(Interpolants i) { return i.texcoord8().xyz; }
};

/// The storm's power: its instance's values (VfxStormLayout), the distortion by the values'
/// strength before U and V's; no dye.
public struct VfxActorStormInstance : IVfxActor
{
    public static float3 values(Interpolants i) { return VfxStormLayout.powerValues(i); }
    public static float2 distortion(float3 values, float2 mapValue)
    {
        return float2(((mapValue.x * values.y) * mat(UVDistortion1UStrength)) * mat(UVDistortionGlobalStrength),
                      ((mapValue.y * values.y) * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength));
    }
    public static float3 dye(float3 color) { return color; }
};

namespace diablo4::storm
{
/// The gradient's U is held inside 0.01..1.
static const float kGradientLow = 0.01;

/// A noise's flow over its UV @p uv, moved by @p strength (by the actor's @p values): two phases
/// half a period apart, as vfxParticleFlowed takes them.
VfxParticleFlowedUv flowed(Interpolants i, float2 uv, float strength, float3 values)
{
    float2 flow = toSigned(sampleMap(flowMap, vfxPair(i, D4_VFX_PAIR_flow)).xy);
    float power = (values.y * strength) * mat(ParticleFlowPower);
    float2 step = float2(power * flow.x, -(flow.y * power));
    float t = (scene::time() * kFlowMapTimeScale) * mat(ParticleFlowSpeed);
    float phase = frac(t);
    VfxParticleFlowedUv f;
    f.looped = mat(ZSwitchParticleFlowLoop) == FlowLoop.Looped;
    f.a = uv - frac(t + 0.5) * step;
    f.b = uv - (f.looped ? phase * step : step);
    f.weight = abs((0.5 - phase) * 2.0);
    return f;
}

/// Noise map @p map on pair @p pair along the flow by @p strength.
float noise(Interpolants i, Texture2D map, uint pair, float strength, float3 values)
{
    VfxParticleFlowedUv f = flowed(i, vfxPair(i, pair), strength, values);
    return f.blend(sampleMapWith(map, vfxNoiseSampler, f.a).x, sampleMapWith(map, vfxNoiseSampler, f.b).x);
}

/// The sphere about the mesh's origin (Sphere Mask Radius by the actor's z, past Offset), soft
/// over Sphere Mask Softness: 0 inside, 1 out, the other way round by Sphere Mask Invert.
float sphere(Interpolants i, float3 values)
{
    float3 p = VfxStormLayout.meshPoint(i);
    float radius = (mat(SphereMaskRadius) * 0.5) * values.z;
    float outside = saturate(((-radius - mat(Offset)) + sqrt((p.x * p.x + p.y * p.y) + p.z * p.z)) / mat(SphereMaskSoftness));
    return mat(SphereMaskInvert) * (outside * -2.0 + 1.0) + outside;
}

/// The colour's length.
float brightness(float3 color) { return sqrt((color.x * color.x + color.y * color.y) + color.z * color.z); }

/// The power's sphere: Sphere Mask Radius by half the values' z, past Offset, soft over twice
/// Sphere Mask Softness; 1 inside, 0 out.
float inside(Interpolants i, float3 values)
{
    float3 p = VfxStormLayout.meshPoint(i);
    float radius = (values.z * 0.5) * mat(SphereMaskRadius);
    float outside = saturate(((-mat(Offset) - radius) + sqrt((p.x * p.x + p.y * p.y) + p.z * p.z)) /
                             (mat(SphereMaskSoftness) * 2.0));
    return saturate(1.0 - outside);
}

/// Where in the sphere the power's distortion starts to let go [inferred].
static const float kHoldStart = 0.2;
/// The second alpha's weight.
static const float kAlpha2Weight = 0.6;
/// The power's mask is held under this.
static const float kMaskCeiling = 0.99;
/// The ring's shift: the sphere's whole inside wraps to just over 0.
static const float kRingShift = 0.001;
/// The core's alpha: (kCoreEnd - inside) * kCoreSharpness under 1; 0.4 at the centre.
static const float kCoreEnd = 1.2;
static const float kCoreSharpness = 3.0;

/// The pixel of the colour @p recolored and alpha @p shaped, glowing @p glow, lit by the simple
/// light on the face's normal (soft, unshadowed) over the draw's SH ambient as a dielectric's;
/// then fogged with the volumes.
float3 shade(Interpolants i, float3 recolored, float shaped, float glow, float exposure)
{
    float glowExposed = glow * mat(EmissiveMultiplier);
    float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                     mat(RemotePlayerAlphaFadeValue);
    float3 tinted = vfxHostileTint(recolored);
    float3 sea = scene::helltideWaterColor();
    float3 albedo = saturate(matOn(RecolorForHelltideWater) ? ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * vfxWet() + tinted
                                                            : tinted);
    float3 P = i.viewPosition();
    float3 N = normalize(cross(ddyCoarse(P), ddxCoarse(P)));
    float3 front = vfx::simpleDiffuseSoft(P, N, simplelight::unshadowed());
    float3 ambient = vertexlight::shAmbient(N) * simplelight::kDielectricAmbient * scene::diffuseScale() * scene::ambientScale();
    float3 lit = ((ambient + scene::diffuseScale() * front) + scene::emissionScale() * emission) * albedo;
    return forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler3,
                                  exposureSampler);
}
} // namespace diablo4::storm

/// `vfx_andariel_stormDamage`, distortion @p D: noise 2 by Alpha Noise Multiplier over noise 1
/// (each along the flow), the shape and the sphere; the forward dissolve; the gradient's colour
/// tinted twice (around the vertex's), its length by the emissive mask the glow.
public struct VfxActorStorm<D : IVfxDistortion> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float2 offset = D.offset<VfxActorSkinned>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float softness = vfxBlendSoftness(gap);
        float noise2 = storm::noise(i, vfx::noiseMap2, D4_VFX_PAIR_noise2, mat(UVDistortionNoise2Strength), values);
        float noise1 = storm::noise(i, vfx::noiseMap1, D4_VFX_PAIR_noise1, mat(UVDistortionNoise1Strength), values);
        float sphere = storm::sphere(i, values);
        portableClip(sphere - kShapeCutoff);

        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
        shapeUv = D.move(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(shape - kShapeCutoff);
        float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * softness,
                                           sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x);
        float masked = shape * sphere;
        float shaped = saturate((saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1) * masked) * mat(AlphaShapeNoiseMultiplier));
        float gradientU = min(max((dissolve * shaped - shaped) * mat(ColorDissolveInfluence) + shaped, storm::kGradientLow), 1.0);
        float2 gradient = float2(gradientU, 1.0 - mat(ColorGradientV) * values.z);
        float3 tinted = sampleMapWith(vfx::colorMap, gradientSampler, gradient).xyz * mat(ColorGlobalTint).xyz;
        float3 color = matOn(UseVertexColor) ? tinted * i.color0().xyz : tinted;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float white = saturate((towardOne(noise2, mat(Noise2AlphaLerpToWhite)) * mat(AlphaNoiseMultiplier)) *
                               towardOne(noise1, mat(Noise1AlphaLerpToWhite)));
        float alphaShaped = dissolve * saturate((mat(AlphaShapeNoiseMultiplier) * masked) * white);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, alphaShaped, gap, exposure);
        float glow = vfxEmissiveMask(i, values) * storm::brightness(tinted);
        return float4(storm::shade(i, recolored, alphaShaped, glow, exposure), alpha);
    }
};

/// `vfx_andariel_stormDamage_power`, distortion @p D: VfxActorStorm unlit, on its instance's
/// values (VfxActorStormInstance); the distortion lets go deep in the sphere; the shape is read
/// across the sphere, capped by the second alpha (`14`) scrolling through it, and wrapped to a
/// ring; the alpha toward its undissolved self in the core; the plain fog.
public struct VfxActorStormPower<D : IVfxDistortion> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorStormInstance.values(i);
        float inside = storm::inside(i, values);
        float2 offset = D.offset<VfxActorStormInstance>(i, values);
        // The game's pow to the first power: NaN, so no hold, before the start.
        float2 held = offset - saturate(powExp2(inside - storm::kHoldStart, 1.0)) * offset;
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float noise2 = storm::noise(i, vfx::noiseMap2, D4_VFX_PAIR_noise2, mat(UVDistortionNoise2Strength), values);
        float noise1 = storm::noise(i, vfx::noiseMap1, D4_VFX_PAIR_noise1, mat(UVDistortionNoise1Strength), values);

        float2 alpha2Uv = float2(held.x + vfxPair(i, D4_VFX_PAIR_alpha2).x, ((1.0 - scene::time()) + inside) + held.y);
        float alpha2 = vfx::alpha2Map.SampleBias(d4Sampler0, alpha2Uv, scene::mipBias() - 2.0).x;
        float2 shapeUv = float2(held.x + vfxPair(i, D4_VFX_PAIR_shape).x, held.y + inside);
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        float capped = min(shape, min(max(alpha2 * storm::kAlpha2Weight, 0.0), 1.0));
        float masked = min(max(capped, 0.0), storm::kMaskCeiling) * frac(inside + storm::kRingShift);

        float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), held, mat(UVDistortionDissolveStrength));
        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * vfxBlendSoftness(gap),
                                           sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x);
        float shaped = saturate((masked * saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1)) * mat(AlphaShapeNoiseMultiplier));
        float gradientU = min(max((dissolve * shaped - shaped) * mat(ColorDissolveInfluence) + shaped, storm::kGradientLow), 1.0);
        float3 graded = sampleMapWith(vfx::colorMap, gradientSampler, float2(gradientU, 1.0 - mat(ColorGradientV))).xyz;
        float3 color = matOn(UseVertexColor) ? graded * i.color0().xyz : graded;
        float3 recolored = vfxRecolor<VfxActorStormInstance>(color * mat(ColorGlobalTint).xyz);

        float white = saturate((towardOne(noise2, mat(Noise2AlphaLerpToWhite)) * mat(AlphaNoiseMultiplier)) *
                               towardOne(noise1, mat(Noise1AlphaLerpToWhite)));
        float alphaShape = saturate((mat(AlphaShapeNoiseMultiplier) * masked) * white);
        float kept = dissolve * alphaShape;
        float core = saturate(1.0 - (storm::kCoreEnd - inside) * storm::kCoreSharpness);
        float alphaShaped = (alphaShape - kept) * core + kept;
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, alphaShaped, gap, exposure);
        float glow = vfxEmissiveMask(i, values) * storm::brightness(graded);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, alphaShaped, glow, exposure)), alpha);
    }
};
