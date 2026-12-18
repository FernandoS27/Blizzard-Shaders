// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Fork A's lit uber forms (graphs/vfx/actor_blend_lit.slang) as the game's compiler ordered their
// products (V5 round 3, fork L1). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

/// `vfx_actor_add_uber_pbr_lit_twoSided`: lit under what the dimming lights leave
/// (actorlight::shadeDimmed).
public struct VfxBlendLitDimmed : IVfxBlendLitForm
{
    public override static float3 shade(pixellight::Pixel px, float3 emission)
    {
        return actorlight::shadeDimmed(px, emission, vfxNoiseSampler);
    }
};

/// VfxBlendLitEmissiveFresnel, its glow scaled by the actor's value before the mask: the fresnel
/// by the value, then by the emissive mask's texel.
public struct VfxBlendLitEmissiveFresnelValued : IVfxBlendLitForm
{
    public override static float glowOf(Interpolants i, float3 values, float fresnel)
    {
        return ((mat(FresnelAddEmissive) + fresnel) * values.x) *
               sampleMap(emissiveMaskMap, vfxPair(i, D4_VFX_PAIR_mask)).x;
    }
    public override static bool movesNormal() { return false; }
};

/// VfxBlendLitCylinder with the deprecated shader's glow: the emissive mask by the fresnel
/// (plus Fresnel Add Emissive) under any fresnel method, whatever the blend; with none, the mask
/// itself, or nothing where the blend is Add.
public struct VfxBlendLitCylinderGlow : IVfxBlendLitForm
{
    public override static bool maskedShape() { return true; }
    public override static float2 noiseSet(Interpolants i) { return VfxBlendLitCylinder.noiseSet(i); }
    public override static float2 normalSet(Interpolants i) { return VfxBlendLitCylinder.normalSet(i); }
    public override static bool movesNormal() { return false; }
    public override static float glowOf(Interpolants i, float3 values, float fresnel)
    {
        float plain = mat(FresnelEmissiveBlendMode) == FresnelBlend.Add ? 0.0 : 1.0;
        return vfxEmissiveMask(i, values) *
               (mat(ZSwitchActorFresnelEmissiveMethod) == FresnelMethod.None ? plain : mat(FresnelAddEmissive) + fresnel);
    }
};

/// The alpha swipe's roughness and metal: neither is a switch, rough outside the water and dielectric.
public struct VfxPbrRoughDielectric : IVfxPbrSource
{
    public static float roughness(Interpolants i) { return 1.0; }
    public static float metal(Interpolants i) { return 0.0; }
};

/// vfxBlendLit on a pixel of Metalness 0, lit by dielectriclight (whose ambient takes the
/// albedo); the form @p L's own light is not used.
float4 vfxBlendLitDielectric<F : IVfxLitFacing>(Interpolants i, float3 recolored, float shaped, float glow, float exposure,
                                                float alpha, float3 normal, float roughness)
{
    float glowExposed = glow * mat(EmissiveMultiplier);
    float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                     mat(RemotePlayerAlphaFadeValue);
    float wet = vfxWet();
    bool water = matOn(RecolorForHelltideWater);
    float3 tinted = vfxHostileTint(recolored);
    float3 sea = scene::helltideWaterColor();
    float3 albedo = saturate(water ? ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * wet + tinted : tinted);
    float wetRoughness = saturate(water ? wet * (vfx::kWaterRoughness - shaped) + shaped : roughness);

    float3 n = vfxNormalIntensity(normal);
    float3 P = i.viewPosition();
    pixellight::Pixel px = pixellight::pixel(P, F.turn(normalize(tangentToView(n, i)), i), normalize(-P), albedo, 0.0,
                                             wetRoughness);
    float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    float3 lit = dielectriclight::shade(px, albedo, albedo * emission, vfxNoiseSampler, epsilon);
    // The fog volumes' far depth shares the exposure's sampler.
    return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                         exposureSampler),
                  alpha);
}

/// VfxActorBlendLit whose metal is no switch (Metalness 0, @p M's roughness): its program has
/// the dielectric's constants folded into its lights (vfxBlendLitDielectric).
public struct VfxActorBlendLitDielectric<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                         M : IVfxPbrSource, F : IVfxLitFacing, L : IVfxBlendLitForm> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float softness = vfxBlendSoftness(gap);
        VfxShape v;
        if (L.maskedShape())
            v = vfxBlendShapeMasked<N, D>(i, values, offset, softness, L.noiseSet(i));
        else
            v = vfxBlendShape<N, D>(i, values, offset, softness);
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
        return vfxBlendLitDielectric<F>(i, recolored, shaped, L.glow(glow, edge), exposure, alpha,
                                        unpackNormal(sampleMap(vfx::normalMap, normalUv).xy), M.roughness(i));
    }
};
