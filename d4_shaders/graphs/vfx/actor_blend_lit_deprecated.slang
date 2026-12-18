// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The deprecated lit uber (V5 round 5, fork T2): `DEPRECATED_vfx_actor_transparent_
// vertexAnimation_twoSided_2UVs`, fork A's lit uber (graphs/vfx/actor_blend_lit.slang) on an
// older shape node: its shape masked by a second map on its own set, which zSwitch UVsets Alpha 1
// picks as it does the shape's, and never cut. Its normal's set is unmoved; it is lit under what
// the dimming lights leave. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_blend_lit_folded";

// The shape mask's pairs: the first set's and the second's.
#ifndef D4_VFX_PAIR_shapeMask
#define D4_VFX_PAIR_shapeMask 0
#endif
#ifndef D4_VFX_PAIR_shapeMaskAlt
#define D4_VFX_PAIR_shapeMaskAlt 0
#endif

/// vfxBlendShape of the older node: the shape by the shape mask (both read through the damage
/// ramp's sampler, as the game binds them), with no cut.
VfxShape vfxBlendShapeMaskMapped<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset,
                                                                    float softness)
{
    float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    bool second = mat(ZSwitchUVsetsAlpha1) == UvSet.Second;
    float2 maskUv = D.move(second ? vfxPair(i, D4_VFX_PAIR_shapeMaskAlt) : vfxPair(i, D4_VFX_PAIR_shapeMask), offset,
                           mat(UVDistortionShapeStrength));
    float2 shapeUv = D.move(second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape), offset,
                            mat(UVDistortionShapeStrength));
    float mask = sampleMapWith(vfx::shapeMaskMap, rampSampler, maskUv).x;
    v.shape = vfx::shapeMap.SampleBias(rampSampler, shapeUv, scene::mipBias() - 2.0).x * mask;

    v.dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * softness, dissolveMap);
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        vfxBlendMaskedV(i, 1.0 - mat(ColorGradientV) * values.z));
    return v;
}

/// The deprecated form: the normal's set unmoved, the deprecated shaders' glow, lit under what the
/// dimming lights leave.
public struct VfxBlendLitDeprecated : IVfxBlendLitForm
{
    public override static bool movesNormal() { return false; }
    public override static float glowOf(Interpolants i, float3 values, float fresnel)
    {
        return VfxBlendLitCylinderGlow.glowOf(i, values, fresnel);
    }
    public override static float3 shade(pixellight::Pixel px, float3 emission)
    {
        return actorlight::shadeDimmed(px, emission, vfxNoiseSampler);
    }
};

/// VfxActorBlendLit on the older shape node (vfxBlendShapeMaskMapped).
public struct VfxActorBlendLitMaskMapped<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                         M : IVfxPbrSource, F : IVfxLitFacing, L : IVfxBlendLitForm> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float softness = vfxBlendSoftness(gap);
        VfxShape v = vfxBlendShapeMaskMapped<N, D>(i, values, offset, softness);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = L.glowOf(i, values, T.fresnelEmissive(vertexFresnel));
        float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) *
                      L.dissolve(i, dissolveUv, softness, v.dissolve);
        float2 edge = L.edge(unlit * T.fresnelAlpha(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = L.color(graded ? color : scale.y * color, edge);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float shaped = L.shaped(i, unlit * T.fresnelAlpha(vertexFresnel), edge);
        float exposure = viewExposure();
        float alpha = L.alpha(i, vfxBlendAlpha(i, shaped, gap, exposure));
        float2 normalUv = L.normalSet(i);
        normalUv = L.movesNormal() ? D.move(normalUv, offset, mat(UVDistortionNormal1Strength)) : normalUv;
        return vfxBlendLit<F, L>(i, recolored, shaped, L.glow(glow, edge), exposure, alpha,
                                 unpackNormal(sampleMap(vfx::normalMap, normalUv).xy), M.roughness(i), M.metal(i));
    }
};
