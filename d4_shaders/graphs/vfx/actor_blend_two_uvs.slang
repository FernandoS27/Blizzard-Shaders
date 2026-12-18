// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_blend_uber_unlit_twoUVs` and `vfx_actor_blend_uber_lit_pbr_twoUVs` (V5 round 3,
// fork A): the skinned forward uber (graphs/vfx/actor_blend.slang, actor_blend_lit.slang) with
// each map on the first or second of its own two UV sets (zSwitch UVsets ...), the dissolve's
// moved by an offset and its CBMatTex transform, the colour's clamped by switch. Its root is
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

#ifndef D4_MATTEX_VFX_DISSOLVE
#define D4_MATTEX_VFX_DISSOLVE 0
#endif

/// Where the twoUVs vertex program puts each map's two UV sets, and the fresnel.
public struct VfxTwoUvsLayout
{
    /// @p packed's second half where switch @p set picks the second set, else its first.
    static float2 pick(float set, float4 packed) { return set == UvSet.Second ? packed.zw : packed.xy; }

    public static float2 dissolve(Interpolants i)
    {
        return mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? i.texcoord(8).xy : i.texcoord(7).xy;
    }
    public static float2 noise1(Interpolants i)
    {
        return mat(ZSwitchUVsetsNoise1) == UvSet.Second ? i.texcoord(11).xy : i.texcoord(10).xy;
    }
    public static float2 noise2(Interpolants i)
    {
        return mat(ZSwitchUVsetsNoise2) == UvSet.Second ? i.texcoord(11).zw : i.texcoord(10).zw;
    }
    public static float2 distortion(Interpolants i) { return pick(mat(ZSwitchUVsetsUVDistortion1), i.texcoord(12)); }
    public static float2 color(Interpolants i) { return pick(mat(ZSwitchUVsetsColor1), i.texcoord(13)); }
    /// The shape's: any other choice than the two reads (0, 0).
    public static float2 shape(Interpolants i)
    {
        float set = mat(ZSwitchUVsetsAlpha1);
        return set == UvSet.First ? i.texcoord(14).xy : set == UvSet.Second ? i.texcoord(14).zw : float2(0.0, 0.0);
    }
    public static float2 normal(Interpolants i) { return pick(mat(ZSwitchUVsetsNormal1), i.texcoord(15)); }
    public static float2 roughness(Interpolants i) { return i.texcoord(16).xy; }
    public static float2 metal(Interpolants i) { return i.texcoord(16).zw; }
    public static float2 mask(Interpolants i) { return pick(mat(ZSwitchUVsetsEmissive), i.texcoord(17)); }
    public static float2 colorMask(Interpolants i) { return i.texcoord(18).xy; }
    public static float4 fresnel(Interpolants i) { return i.texcoord(19); }
};

/// The twoUVs forms' front: vfxBlendShape's and VfxActorBlendUnlit's nodes on their own sets,
/// the actor's values (VfxActorSkinned) and its distortion without a global strength.
struct VfxTwoUvsFront
{
    float2 offset;
    float gap;
    /// The shape's alpha before (unlit) and after (shaped) the vertex fresnel.
    float unlit, shaped;
    float glow;
    float3 recolored;

    static VfxTwoUvsFront make(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, VfxTwoUvsLayout.distortion(i)).xy);
        VfxTwoUvsFront f;
        f.offset = float2((mat(UVDistortion1UStrength) * mapped.x) * values.y, (mapped.y * mat(UVDistortion1VStrength)) * values.y);
        f.gap = forward::depthGap(i.viewPosition().z, i.position().xy);

        float2 dissolveUv = VfxTwoUvsLayout.dissolve(i) + float2(mat(DissolveMaskUVOffsetX), mat(DissolveMaskUVOffsetY));
        dissolveUv = heroVfxMove(D4_MATTEX_VFX_DISSOLVE, dissolveUv, f.offset * mat(UVDistortionDissolveStrength));
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        VfxShape v;
        v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler,
                                 f.offset * mat(UVDistortionNoise1Strength) + VfxTwoUvsLayout.noise1(i)).x;
        v.noise2 = VfxNoiseTwo.sample(f.offset * mat(UVDistortionNoise2Strength) + VfxTwoUvsLayout.noise2(i));
        float2 shapeUv = f.offset * mat(UVDistortionShapeStrength) + VfxTwoUvsLayout.shape(i);
        v.shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(v.shape - kShapeCutoff);
        v.dissolve = vfx::uberDissolve(mat(AlphaDissolve) * VfxLayout.dissolveAmount(i), dissolveMap);

        // The gradient's U: the shape by its noise, not lerped by a gradient influence.
        float shapedNoise = saturate((VfxNoiseTwo.shape(v.noise1, v.noise2) * v.shape) * mat(AlphaShapeNoiseMultiplier));
        float colorMask = sampleMap(vfx::colorMaskMap, VfxTwoUvsLayout.colorMask(i)).x;
        float under = 1.0 - mat(ColorGradientV) * values.z;
        float2 along = float2((shapedNoise * v.dissolve - shapedNoise) * mat(ColorDissolveInfluence) + shapedNoise,
                              (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);

        float4 vertexFresnel = VfxTwoUvsLayout.fresnel(i);
        float2 scale = VfxFormVertexAnim.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * along.x, along.y));
        float mask = sampleMap(emissiveMaskMap, VfxTwoUvsLayout.mask(i)).x * values.x;
        f.glow = vfxGlow(mask, VfxFormVertexAnim.fresnelEmissive(vertexFresnel));

        float2 colorSet = VfxTwoUvsLayout.color(i);
        colorSet = float2(matOn(Color1UClamped) ? saturate(colorSet.x) : colorSet.x,
                          matOn(Color1VClamped) ? saturate(colorSet.y) : colorSet.y);
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float2 colorUv = f.offset * mat(UVDistortionColorStrength) + colorSet;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        f.recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        f.unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<VfxNoiseTwo>(v)) * v.dissolve;
        f.shaped = f.unlit * VfxFormVertexAnim.fresnelAlpha(vertexFresnel);
        return f;
    }
};

/// `vfx_actor_blend_uber_unlit_twoUVs`: the front, lit by its own emission, under the fog @p F.
public struct VfxActorBlendTwoUvs<F : IVfxBlendFog> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxTwoUvsFront f = VfxTwoUvsFront.make(i);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, f.shaped, f.gap, exposure);
        return float4(F.apply(i, vfxBlendColor(f.recolored, f.shaped, f.glow, exposure)), alpha);
    }
};

/// `vfx_actor_blend_uber_lit_pbr_twoUVs`: the front lit as graphs/vfx/actor_blend_lit.slang
/// lights it, its normal (unmoved), roughness and metal maps on sets of their own; no back face
/// turns its normal.
public struct VfxActorBlendTwoUvsLit : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxTwoUvsFront f = VfxTwoUvsFront.make(i);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, f.shaped, f.gap, exposure);
        return vfxBlendLit<VfxLitFacingNone, VfxBlendLitPlain>(
            i, f.recolored, f.shaped, f.glow, exposure, alpha, unpackNormal(sampleMap(vfx::normalMap, VfxTwoUvsLayout.normal(i)).xy),
            sampleMap(vfx::roughnessMap, VfxTwoUvsLayout.roughness(i)).x, sampleMap(vfx::metalMap, VfxTwoUvsLayout.metal(i)).x);
    }
};
