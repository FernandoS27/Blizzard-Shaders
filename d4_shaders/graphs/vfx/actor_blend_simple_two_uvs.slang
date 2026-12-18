// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_blend_uber_lit_simpleLighting_twoUVs` (V5 round 3, fork B): the twoUVs forward uber
// (graphs/vfx/actor_blend_two_uvs.slang: each map on the first or second of its own two UV sets)
// on a rigid effect's values, with the normal and metal maps on their sets, under the simple
// light (graphs/vfx/actor_blend_simple_lit.slang); then the fog volumes. Its root is
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_blend_two_uvs";
__include "graphs/vfx/actor_blend_simple_lit";

/// Where the rigid twoUVs form carries its values.
public struct VfxTwoUvsRigidLayout
{
    public static float3 values(Interpolants i) { return i.texcoord(9).xyz; }
};

/// The rigid twoUVs form: its values (VfxTwoUvsRigidLayout), its distortion without a global
/// strength; no dye.
public struct VfxActorTwoUvsRigid : IVfxActor
{
    public static float3 values(Interpolants i) { return VfxTwoUvsRigidLayout.values(i); }
    public static float2 distortion(float3 values, float2 mapValue)
    {
        return float2((mapValue.x * values.y) * mat(UVDistortion1UStrength), (mat(UVDistortion1VStrength) * values.y) * mapValue.y);
    }
    public static float3 dye(float3 color) { return color; }
};

/// VfxTwoUvsFront on the values and distortion of @p A.
struct VfxTwoUvsFrontOf<A : IVfxActor>
{
    float2 offset;
    float gap;
    /// The shape's alpha before (unlit) and after (shaped) the vertex fresnel.
    float unlit, shaped;
    float glow;
    float3 recolored;

    static VfxTwoUvsFrontOf<A> make(Interpolants i)
    {
        float3 values = A.values(i);
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, VfxTwoUvsLayout.distortion(i)).xy);
        VfxTwoUvsFrontOf<A> f;
        f.offset = A.distortion(values, mapped);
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
        f.recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        f.unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<VfxNoiseTwo>(v)) * v.dissolve;
        f.shaped = f.unlit * VfxFormVertexAnim.fresnelAlpha(vertexFresnel);
        return f;
    }
};

/// `vfx_actor_blend_uber_lit_simpleLighting_twoUVs`: the front on the values of @p A, its
/// recoloured colour toward Helltide's water the albedo, its glow the emission, the normal and
/// metal maps on their sets, under the simple light; one-sided.
public struct VfxActorBlendSimpleLitTwoUvs<A : IVfxActor> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxTwoUvsFrontOf<A> f = VfxTwoUvsFrontOf<A>.make(i);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, f.shaped, f.gap, exposure);

        float glowExposed = f.glow * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        float wet = vfxWet();
        float3 tinted = vfxHostileTint(f.recolored);
        float3 sea = scene::helltideWaterColor();
        float3 albedo = saturate(matOn(RecolorForHelltideWater) ?
                                     ((sea - tinted) + (sea * vfx::kWaterDarken) * f.shaped) * wet + tinted : tinted);

        float3 n = vfxNormalIntensity(unpackNormal(sampleMap(vfx::normalMap, VfxTwoUvsLayout.normal(i)).xy));
        float metal = saturate(sampleMap(vfx::metalMap, VfxTwoUvsLayout.metal(i)).x);
        float3 P = i.viewPosition();
        float3 lit = simplelight::shade(P, normalize(tangentToView(n, i)), albedo, metal, emission);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
