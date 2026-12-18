// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Two simply lit forward ubers (V5 round 3, fork L3) that differ from
// graphs/vfx/actor_blend_simple_lit.slang's only in their shape, glow and alpha:
// `vfx_actor_blend_uber_lit_simpleLighting_vertexAnim_skinEnabled_tornado`, whose one VFX sampler
// also reads the shape, and `vfx_actor_unique_dark_shroud`, whose vertex passes the emissive
// fresnel apart and a switch on the dissolve. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_blend_simple_lit";

#ifndef D4_VFX_FRESNEL_EMISSIVE
#define D4_VFX_FRESNEL_EMISSIVE 15
#endif

/// The dark shroud's second fresnel interpolant (graphs/vertex/vfx/actor_unique.slang's
/// VfxShroudFresnelRaw).
public struct VfxShroudLayout
{
    /// The emissive fresnel.
    public static float emissiveFresnel(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL_EMISSIVE).x; }
};

/// vfxBlendShape as the tornado reads it: alpha 1 raw on its pair (no second set, no
/// distortion) through the noise's sampler, unclipped; the gradient takes the shape's noise
/// times the shape, without Shape Mask Color Gradient Influence.
VfxShape vfxTornadoShape<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness)
{
    float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    v.shape = vfx::shapeMap.SampleBias(vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_shape), scene::mipBias() - 2.0).x;

    v.dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * softness, dissolveMap);
    float shaped = saturate((mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2)) * v.shape);
    float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    float under = 1.0 - mat(ColorGradientV) * values.z;
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
    return v;
}

/// What a variant changes: its shape node, its glow from the emissive mask and the vertex
/// fresnel, and how the shape's alpha joins the dissolve.
interface IVfxSimpleShaping
{
    static VfxShape shape<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness);
    static float glow(Interpolants i, float mask, float4 fresnel);
    static float unlit(float shapeAlpha, float dissolve, float4 fresnel);
}

/// The tornado: vfxTornadoShape; the mask is the glow, no fresnel.
public struct VfxSimpleShapingTornado : IVfxSimpleShaping
{
    static VfxShape shape<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness)
    {
        return vfxTornadoShape<N, D>(i, values, offset, softness);
    }
    public static float glow(Interpolants i, float mask, float4 fresnel) { return mask; }
    public static float unlit(float shapeAlpha, float dissolve, float4 fresnel) { return shapeAlpha * dissolve; }
};

/// The dark shroud: V3's shape node; the emissive fresnel from its own interpolant; the
/// dissolve kept where the vertex says the shroud has formed (the fresnel's w).
public struct VfxSimpleShapingShroud : IVfxSimpleShaping
{
    static VfxShape shape<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness)
    {
        return vfxBlendShape<N, D>(i, values, offset, softness);
    }
    public static float glow(Interpolants i, float mask, float4 fresnel) { return vfxGlow(mask, VfxShroudLayout.emissiveFresnel(i)); }
    public static float unlit(float shapeAlpha, float dissolve, float4 fresnel) { return (dissolve * fresnel.w) * shapeAlpha; }
};

/// VfxDistortionTwoMaps unscaled by the actor's values (the dark shroud).
public struct VfxDistortionTwoMapsUnscaled : IVfxDistortion
{
    public static float2 offset<A : IVfxActor>(Interpolants i, float3 values)
    {
        float2 map2 = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion2)).xy);
        float2 map1 = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xy);
        float2 sum = float2(mat(UVDistortion1UStrength) * map1.x + mat(UVDistortion2UStrength) * map2.x,
                            mat(UVDistortion1VStrength) * map1.y + mat(UVDistortion2VStrength) * map2.y);
        return mat(UVDistortionGlobalStrength) * sum;
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return VfxDistortionTwoMaps.move(uv, offset, strength); }
};

/// The normal map (vfxSimpleMappedNormal) on a pixel with no metal (the dark shroud).
public struct VfxSimpleMappedDielectric : IVfxSimpleForm
{
    public static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset) { return vfxSimpleMappedNormal<D>(i, offset); }
    public static float3 shade(Interpolants i, float3 N, float3 albedo, float emission)
    {
        return simplelight::shadeDielectric(i.viewPosition(), N, albedo, emission);
    }
};

/// VfxActorBlendSimpleLit with the shape, glow and alpha of variant @p H.
public struct VfxActorBlendSimpleShaped<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                        S : IVfxSimpleForm, F : IVfxLitFacing, H : IVfxSimpleShaping> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = H.shape<N, D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = H.glow(i, S.mask(i, values), vertexFresnel);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float shapeAlpha = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v));
        float shaped = H.unlit(shapeAlpha, v.dissolve, vertexFresnel) * T.fresnelAlpha(vertexFresnel);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        float wet = vfxWet();
        float3 tinted = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();
        float3 albedo = saturate(matOn(RecolorForHelltideWater) ?
                                     ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * wet + tinted : tinted);

        float3 P = i.viewPosition();
        float3 lit = S.shade(i, F.turn(S.normal<D>(i, offset), i), albedo, emission);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
