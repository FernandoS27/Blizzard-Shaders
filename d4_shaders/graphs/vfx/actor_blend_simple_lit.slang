// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_blend_uber_lit_simpleLighting` and its forms (V5 round 3, fork B): the lit forward
// uber's surface (graphs/vfx/actor_blend_lit.slang: the recoloured colour toward Helltide's water
// as the albedo, its glow the emission, the normal map on the mesh's tangent frame or the mesh's
// normal, Metalness) under the simple light, diffuse only with one compare per shadow
// (nodes/vfx/simple_lighting.slang); then the fog volumes. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_blend_lit";

/// What a simply lit form lights: its normal, before its back face turns it, and how; and its
/// emissive mask by the values' scale.
public interface IVfxSimpleForm
{
    static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset);
    static float3 shade(Interpolants i, float3 N, float3 albedo, float emission);
    static float mask(Interpolants i, float3 values) { return vfxEmissiveMask(i, values); }
}

/// The normal map on the mesh's tangent frame, moved by the distortion.
float3 vfxSimpleMappedNormal<D : IVfxDistortion>(Interpolants i, float2 offset)
{
    float2 uv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
    return normalize(tangentToView(vfxNormalIntensity(unpackNormal(sampleMap(vfx::normalMap, uv).xy)), i));
}

/// The normal map (vfxSimpleMappedNormal); the metal @p M's; where @p kFiltered
/// (`_vertexAnim_skinEnabled`), the per-pixel light's filtered shadows.
public struct VfxSimpleMapped<M : IVfxPbrSource, let kFiltered : bool> : IVfxSimpleForm
{
    public static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset) { return vfxSimpleMappedNormal<D>(i, offset); }
    public static float3 shade(Interpolants i, float3 N, float3 albedo, float emission)
    {
        return simplelight::shade(i.viewPosition(), N, albedo, saturate(M.metal(i)), emission, kFiltered);
    }
};

/// `_vertexAnim`: the mesh's normal, which has no map, and no metal.
public struct VfxSimpleVertexAnim : IVfxSimpleForm
{
    public static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset) { return normalize(i.viewNormal()); }
    public static float3 shade(Interpolants i, float3 N, float3 albedo, float emission)
    {
        return simplelight::shadeDielectric(i.viewPosition(), N, albedo, emission);
    }
};

/// Form @p F without an emissive mask (`_noise_directional`): the values' scale alone.
public struct VfxSimpleUnmasked<F : IVfxSimpleForm> : IVfxSimpleForm
{
    public static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset) { return F.normal<D>(i, offset); }
    public static float3 shade(Interpolants i, float3 N, float3 albedo, float emission) { return F.shade(i, N, albedo, emission); }
    public override static float mask(Interpolants i, float3 values) { return values.x; }
};

/// One-sided: the normal as it is.
public struct VfxLitFacingNever : IVfxLitFacing
{
    public static float3 turn(float3 normal, Interpolants i) { return normal; }
};

/// The simply lit forward uber: values @p A, noise @p N, distortion @p D, what the vertex fresnel
/// scales @p T, the form @p S and its back face's normal @p F.
public struct VfxActorBlendSimpleLit<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                     S : IVfxSimpleForm, F : IVfxLitFacing> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = vfxBlendShape<N, D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = vfxGlow(S.mask(i, values), T.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = unlit * T.fresnelAlpha(vertexFresnel);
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
