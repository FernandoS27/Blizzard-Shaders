// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_vfx_spiritTear` (V5 round 3, fork L4): fork C's spirit realm actor
// (graphs/vfx/actor_aberrated.slang) with its colour fading up uv0's V, its alpha lifted along
// it, and the three-noise uber's glow (graphs/vfx/actor_blend_three_noise.slang). The UV pairs
// are packed from TEXCOORD9 (D4_VFX_PAIR_<role>), the vertex fresnel after them
// (D4_VFX_FRESNEL). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/trail_aberrated";
__include "graphs/vfx/actor_blend_three_noise";

/// Where the tear keeps its uv0's V, along which it fades [inferred: from its root up].
struct VfxSpiritTearLayout
{
    [ForceInline] static float along(Interpolants i) { return i.texcoord7().y; }
};

namespace diablo4::spirittear
{
/// The colour's fade: what is left of uv0's V to this power.
static const float kFadePower = 5.0;
/// The alpha the tear's far end reaches.
static const float kLiftedAlpha = 3.5;
} // namespace diablo4::spirittear

/// The spirit tear, noises @p N: VfxActorAberratedForward faded and lifted along uv0's V.
public struct VfxActorSpiritTear<N : IVfxTrailAberratedNoise> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float3 values = VfxActorSkinned.values(i);
        float2 offset = VfxDistortionTwoMaps.offset<VfxActorSkinned>(i, values);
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
        float3 hsv = rgbToHsv(N.colorTaps(shape, t));
        float3 turned = hsvToRgb(float3(frac(mat(HueOffset) + hsv.x), hsv.y, 1.0));
        float along = VfxSpiritTearLayout.along(i);
        float fade = powExp2(1.0 - along, spirittear::kFadePower);
        float3 lit = color * hsv.z;
        // Blue takes the fade before its hue, as the game orders it.
        float3 tinted = float3((lit.x * turned.x) * fade, (lit.y * turned.y) * fade, (lit.z * fade) * turned.z);
        tinted = matOn(UseVertexColor) ? tinted * i.color0().xyz : tinted;
        float3 recolored = vfxRecolor<VfxActorSkinned>(tinted * mat(ColorGlobalTint).xyz);

        float exposure = viewExposure();
        float alphaShaped = (saturate((mat(AlphaShapeNoiseMultiplier) * shape) * N.alpha(t)) * dissolve) *
                            VfxFormVertexAnim.fresnelAlpha(vertexFresnel);
        float lifted = (spirittear::kLiftedAlpha - alphaShaped) * along + alphaShaped;
        float alpha = vfxBlendAlpha(i, lifted, gap, exposure);
        float2 maskUv = VfxDistortionTwoMaps.move(vfxPair(i, D4_VFX_PAIR_mask), offset, mat(UVDistortionEmissiveMapStrength));
        float glow = vfxThreeNoiseGlow(sampleMap(vfx::emissiveGlowMask, maskUv).x * values.x, VfxFormVertexAnim.fresnelEmissive(vertexFresnel));
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, lifted, glow, exposure)), alpha);
    }
};
