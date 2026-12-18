// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_blend_uber_unlit_flipbookVerticalScroll_noise1uv2` (V5 round 3, fork L3): the
// instanced forward uber (graphs/vfx/actor_blend.slang) whose shape steps through a flipbook as
// the flipbook trail's does (graphs/vfx/trail_forms.slang), by a second alpha (14); its
// distortion grows over each frame. Its maps sit on uv sets the switches pick (the dissolve's
// on uv0 or uv1, moved by an offset and its CBMatTex transform, as the twoUVs forms'), its
// colour clamped by switch. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_two_uvs";
__include "graphs/vfx/trail_forms";

#ifndef D4_VFX_PAIR_maskAlt
#define D4_VFX_PAIR_maskAlt 0
#endif
#ifndef D4_VFX_PAIR_colorAlt
#define D4_VFX_PAIR_colorAlt 0
#endif
#ifndef D4_MATTEX_VFX_DISSOLVE
#define D4_MATTEX_VFX_DISSOLVE 0
#endif

/// Where the flipbook form keeps its values (glow x, distortion strength y, gradient V z) and
/// its flipbook's start (w) [inferred: a random 0..1 of the instance's], and the sets its
/// switches pick.
public struct VfxFlipbookScrollLayout
{
    public static float3 values(Interpolants i) { return i.texcoord(9).xyz; }
    public static float random(Interpolants i) { return i.texcoord(9).w; }
    public static float2 color(Interpolants i)
    {
        return mat(ZSwitchUVsetsColor1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_colorAlt) : vfxPair(i, D4_VFX_PAIR_color);
    }
    public static float2 mask(Interpolants i)
    {
        return mat(ZSwitchUVsetsEmissive) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_maskAlt) : vfxPair(i, D4_VFX_PAIR_mask);
    }
};

/// The flipbook form: its values (VfxFlipbookScrollLayout), the distortion map's offset by the
/// U and V strengths and the instance's strength, grown over each flipbook frame; noise 1 and 2;
/// the vertex fresnel's four lanes (VfxFormVertexAnim); no dye; the plain fog.
public struct VfxActorBlendFlipbookScroll : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxFlipbookScrollLayout.values(i);
        float t = vfx::flipbookTime();
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler,
                                               vfxRopeUv(i, mat(PerMeterUVUVDistortion1), D4_VFX_PAIR_distortionPM,
                                                         D4_VFX_PAIR_distortion)).xy);
        float strength = min(t - floor(t), 1.0) * values.y;
        float2 offset = float2((mat(UVDistortion1UStrength) * mapped.x) * strength, (mapped.y * mat(UVDistortion1VStrength)) * strength);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);

        float2 dissolveUv = VfxTwoUvsLayout.dissolve(i) + float2(mat(DissolveMaskUVOffsetX), mat(DissolveMaskUVOffsetY));
        dissolveUv = heroVfxMove(D4_MATTEX_VFX_DISSOLVE, dissolveUv, offset * mat(UVDistortionDissolveStrength));
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        VfxShape v;
        v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, offset * mat(UVDistortionNoise1Strength) + vfxPair(i, D4_VFX_PAIR_noise1)).x;
        v.noise2 = VfxNoiseTwo.sample(offset * mat(UVDistortionNoise2Strength) + vfxPair(i, D4_VFX_PAIR_noise2));
        float frame = 1.0 / mat(FlipbookCount);
        float start = matOn(UseRandomFlipbookStart) ? floor(mat(FlipbookCount) * VfxFlipbookScrollLayout.random(i)) : 0.0;
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        shapeUv = float2(((shapeUv.x + floor(t)) + mat(UVDistortionShapeStrength) * offset.x) * frame + start,
                         (frame * offset.y) * mat(UVDistortionShapeStrength) + shapeUv.y);
        v.shape = sampleMap(vfx::shapeMap, shapeUv).x * sampleMap(vfx::alpha2Map, vfxPair(i, D4_VFX_PAIR_alpha2)).x;
        v.dissolve = vfx::uberDissolve(mat(AlphaDissolve) * VfxLayout.dissolveAmount(i), dissolveMap);

        float shapeNoise = mat(AlphaShapeNoiseMultiplier) * VfxNoiseTwo.shape(v.noise1, v.noise2);
        float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
        float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = VfxFormVertexAnim.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * ((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped),
                                                  (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under));
        float mask = sampleMap(emissiveMaskMap, VfxFlipbookScrollLayout.mask(i)).x * values.x;
        float glow = vfxGlow(mask, VfxFormVertexAnim.fresnelEmissive(vertexFresnel));

        float2 colorSet = VfxFlipbookScrollLayout.color(i);
        colorSet = float2(matOn(Color1UClamped) ? saturate(colorSet.x) : colorSet.x,
                          matOn(Color1VClamped) ? saturate(colorSet.y) : colorSet.y);
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float2 colorUv = offset * mat(UVDistortionColorStrength) + colorSet;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<VfxNoiseTwo>(v)) * v.dissolve;
        float shapedAlpha = unlit * VfxFormVertexAnim.fresnelAlpha(vertexFresnel);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shapedAlpha, gap, exposure);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, shapedAlpha, glow, exposure)), alpha);
    }
};
