// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The `vfx_actor` uber's soft forms (layer 22: `vfx_actor_gSoft_uber_lit_pbr_vertexAnim`, the
// waterfall and the G-buffer water): the G-buffer forms' surfaces, their dissolve softened over
// the depth gap as the forward forms' (vfxBlendSoftness), laid over the G-buffer by their alpha
// (roots/blend/gbuffer_blend_ps.slang).

#include "prelude.slangh"

/// The depth gap behind the pixel.
float vfxSoftGap(Interpolants i) { return forward::depthGap(i.viewPosition().z, i.position().xy); }

/// vfxShape with the dissolve softened over the depth gap @p gap.
VfxShape vfxSoftShape<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float gap)
{
    VfxShape v = vfxBlendShapeUnmasked<N, D>(i, values, offset, vfxBlendSoftness(gap));
    v.gradient.y = vfxBlendMaskedV(i, v.gradient.y);
    return v;
}

/// `vfx_actor_gbuffer_unique_waterfall`: `_vertexAnim`'s form, the waterfalls' dissolve
/// (vfxWaterfallDissolve), its coverage dithered where Use Dithered Alpha says.
public struct VfxFormWaterfall : IVfxTestedForm
{
    public override static float2 fresnelColor(float4 fresnel) { return VfxFormVertexAnim.fresnelColor(fresnel); }
    public static float fresnelAlpha(float4 fresnel) { return VfxFormVertexAnim.fresnelAlpha(fresnel); }
    public override static float fresnelEmissive(float4 fresnel) { return VfxFormVertexAnim.fresnelEmissive(fresnel); }
    public static float roughness(Interpolants i) { return VfxFormVertexAnim.roughness(i); }
    public static float metal(Interpolants i) { return VfxFormVertexAnim.metal(i); }
    public override static float coverage(Interpolants i, float alpha)
    {
        return matOn(UseDitheredAlpha) ? (alpha >= ditherThreshold(i.position().xy) ? 1.0 : 0.0) : alpha;
    }
    public override static float dissolve(Interpolants i, float2 dissolveUv, float gap, float dissolve)
    {
        return vfxWaterfallDissolve(i, dissolveUv, gap);
    }
};

/// VfxActorUberTested's surface with the soft forms' alpha: the dissolve softened (vfxSoftShape),
/// the alpha faded in over Alpha Soft Distance (inverted by Invert Soft Alpha) and out over
/// Alpha Soft Fade Out Distance where on, where the G-buffer form takes 0 for each.
public struct VfxActorSoftUberTested<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                     M : IVfxDissolveNormal> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float gap = vfxSoftGap(i);
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxSoftShape<N, D>(i, values, offset, gap);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = vfxGlow(vfxEmissiveMask(i, values), T.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) *
                      T.dissolve(i, dissolveUv, gap, v.dissolve);
        float shaped = T.shaped(i, unlit * T.fresnelAlpha(vertexFresnel));
        float alpha = matOn(UseVertexAlpha) ? shaped * i.color0().w : shaped;
        float soft = forward::softFade(gap, mat(AlphaSoftDistance));
        alpha = alpha * (matOn(InvertSoftAlpha) ? 1.0 - soft : soft);
        alpha = matOn(UseAlphaSoftFadeOutDistance) ? (1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance))) * alpha
                                                    : alpha;
        float exposure = viewExposure();
        float ev = exposureLevel(exposure);
        alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
        alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed;

        // Helltide's water, as VfxActorUberTested's.
        float wet = vfxWet();
        bool water = matOn(RecolorForHelltideWater);
        float3 albedo = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();

        Surface s;
        s.albedo = water ? ((sea - albedo) + (sea * vfx::kWaterDarken) * shaped) * wet + albedo : albedo;
        s.roughness = water ? wet * (vfx::kWaterRoughness - shaped) + shaped : T.roughness(i);
        s.metal = T.metal(i);
        s.ao = 1.0;
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        float3 n = M.normal(unpackNormal(sampleMap(vfx::normalMap, normalUv).xy), unlit);
        n = float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);
        s.normal = rsqrt(dot(n, n)) * n;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = T.coverage(i, alpha * mat(RemotePlayerAlphaFadeValue));
        return s;
    }
};

/// VfxActorUberAnim's surface over vfxSoftShape: the vertex fresnel's emissive (x) and alpha
/// (y), the normal's intensity and Helltide's water.
public struct VfxActorSoftUberAnim<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, P : IVfxPbrSource> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxSoftShape<N, D>(i, values, offset, vfxSoftGap(i));
        float2 gradient = vfxGradientClamp(v.gradient);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float glow = vfxGlow(vfxEmissiveMask(i, values), vertexFresnel.x);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        colorUv = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? gradient : colorUv;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float fresnelAlpha = mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.y;
        float alpha = saturate(((saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve) *
                                fresnelAlpha) * mat(AlphaBrightnessGlobal));
        float threshold = ditherThreshold(i.position().xy);
        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() :
                         glowExposed;

        Surface s;
        s.albedo = vfxWaterAlbedo(vfxHostileTint(recolored));
        s.roughness = vfxWaterRoughness(P.roughness(i));
        s.metal = P.metal(i);
        s.ao = 1.0;
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        s.normal = vfxNormalIntensity(unpackNormal(sampleMap(vfx::normalMap, normalUv).xy));
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = ((i.color1().x >= threshold ? 1.0 : 0.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};
