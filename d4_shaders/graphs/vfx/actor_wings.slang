// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_blend_uber_lit_pbr_vertexAnim_vrig_wings_skinEnabled_noDOF` (V5 round 3, fork
// L4): despite its name, V3's unlit forward uber (graphs/vfx/actor_blend.slang) on a skinned
// actor's values, its noise 1 and its alpha's dissolve read along a flow map (`88`) in two
// phases half a period apart; a noise mask (`87`) over how much of the noise the shape keeps;
// the glow the shaped gradient's U, with no emissive mask; the fresnel's scales by Fresnel
// Toggle (VfxFormVertexAnim). The UV pairs are packed from TEXCOORD8 (D4_VFX_PAIR_<role>), the
// vertex fresnel after them (D4_VFX_FRESNEL). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

// The flow map's and the noise mask's pairs.
#ifndef D4_VFX_PAIR_wingFlow
#define D4_VFX_PAIR_wingFlow 0
#endif
#ifndef D4_VFX_PAIR_noiseMask
#define D4_VFX_PAIR_noiseMask 0
#endif

namespace diablo4::wings
{
/// The flow at the pixel: two phases of the clock (Flow Speed a second) half a period apart,
/// each a step back along the flow by Flow Power (a), and the weight that blends them.
struct Flow
{
    float2 stepA;
    float2 stepB;
    float weight;

    /// The map's value from its reads at the phase half a period on (@p atA) and this one's.
    float blend(float atA, float atB) { return (atA - atB) * weight + atB; }
};

Flow flow(Interpolants i)
{
    float2 step = toSigned(sampleMap(flowMap, vfxPair(i, D4_VFX_PAIR_wingFlow)).xy) * -mat(FlowPower);
    float t = scene::time() * mat(FlowSpeed);
    float phase = frac(t);
    Flow f;
    f.stepA = frac(t + 0.5) * step;
    f.stepB = phase * step;
    f.weight = abs((phase - 0.5) * 2.0);
    return f;
}

/// @p value kept toward the shape @p shape where the noise mask is under 1.
float masked(float value, float shape, float influence) { return (value - shape) * influence + shape; }
} // namespace diablo4::wings

/// The wings.
public struct VfxActorWings : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float2 offset = VfxDistortionMapped.offset<VfxActorSkinned>(i, values);
        wings::Flow f = wings::flow(i);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float softness = vfxBlendSoftness(gap);

        float2 noiseUv = VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
        float noise1 = f.blend(sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, f.stepA * mat(AlphaNoiseFlowIntensity) + noiseUv).x,
                               sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, f.stepB * mat(AlphaNoiseFlowIntensity) + noiseUv).x);
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
        shapeUv = VfxDistortionMapped.move(shapeUv, offset, mat(UVDistortionShapeStrength));
        float2 dissolveUv = VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        float influence = (sampleMap(vfx::noiseMaskMap, vfxPair(i, D4_VFX_PAIR_noiseMask)).x - 1.0) * mat(AlphaNoiseMaskInfluence) + 1.0;
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(shape - kShapeCutoff);

        float amount = (mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * softness;
        float dissolve = vfx::uberDissolve(amount, dissolveMap);
        float shapeNoise = mat(AlphaShapeNoiseMultiplier) * noise1;
        float shaped = saturate(mat(ShapeMaskColorGradientInfluence) * ((shape - shapeNoise) + (shapeNoise - shape) * influence) + shapeNoise);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = VfxFormVertexAnim.fresnelColor(vertexFresnel);
        float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float2 gradient = vfxGradientClamp(float2(scale.x * ((shaped * dissolve - shaped) * mat(ColorDissolveInfluence) + shaped),
                                                  (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under));
        float2 colorUv = VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float flowed = f.blend(sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, mat(DissolveFlowmapPower) * f.stepA + dissolveUv).x,
                               sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, mat(DissolveFlowmapPower) * f.stepB + dissolveUv).x);
        float white = saturate(towardOne(noise1, mat(Noise1AlphaLerpToWhite)));
        float alphaShape = saturate(wings::masked(white * shape, shape, influence) * mat(AlphaShapeNoiseMultiplier));
        // The alpha's dissolve takes the soft edge uninverted.
        float soft = matOn(UseAlpha2SoftDistance) ? forward::softFade(gap, mat(Alpha2SoftDistance)) : 1.0;
        float keep = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * soft, flowed);
        float alphaShaped = (alphaShape * keep) * VfxFormVertexAnim.fresnelAlpha(vertexFresnel);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, alphaShaped, gap, exposure);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, alphaShaped, shaped, exposure)), alpha);
    }
};
