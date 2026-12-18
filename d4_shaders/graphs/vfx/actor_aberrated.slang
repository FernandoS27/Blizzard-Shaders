// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The spirit realm's actors (V5 round 3, fork C),
// `vfx_actor_blend_unique_unlit_spiritRealm_chromaticAberration` and its `_noDOF` and
// `_postDist_TEST` forms: the aberrated trail's noises, shape and colour
// (graphs/vfx/trail_aberrated.slang) on a skinned actor's values, recoloured with the actor's
// dye and laid as the unlit uber's forward colour and alpha (nodes/vfx/actor_blend.slang). The
// UV pairs are packed from TEXCOORD8 (D4_VFX_PAIR_<role>), the vertex fresnel after them
// (D4_VFX_FRESNEL). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/trail_aberrated";

/// The spirit realm's actor: the noises N three taps apart, their hue turning the colour (by the
/// colour, then the vertex's colour, then the tint), then the unlit uber's tail with the fog.
public struct VfxActorAberratedForward<N : IVfxTrailAberratedNoise> : IVfxForwardGraph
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
        float3 tinted = (color * hsv.z) * turned;
        tinted = matOn(UseVertexColor) ? tinted * i.color0().xyz : tinted;
        float3 recolored = vfxRecolor<VfxActorSkinned>(tinted * mat(ColorGlobalTint).xyz);

        float exposure = viewExposure();
        float alphaShaped = (saturate((mat(AlphaShapeNoiseMultiplier) * shape) * N.alpha(t)) * dissolve) *
                            VfxFormVertexAnim.fresnelAlpha(vertexFresnel);
        float alpha = vfxBlendAlpha(i, alphaShaped, gap, exposure);
        float2 maskUv = VfxDistortionTwoMaps.move(vfxPair(i, D4_VFX_PAIR_mask), offset, mat(UVDistortionEmissiveMapStrength));
        float glow = vfxGlow(sampleMap(vfx::emissiveGlowMask, maskUv).x * values.x, VfxFormVertexAnim.fresnelEmissive(vertexFresnel));
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, alphaShaped, glow, exposure)), alpha);
    }
};
