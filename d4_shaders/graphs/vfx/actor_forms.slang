// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The `vfx_actor_gbuffer` uber's other forms (P30), on graphs/vfx/actor.slang's nodes:
// each spells its own tail in the game's order.

#include "prelude.slangh"

// The UV sets' places, as graphs/vfx/actor.slang takes them (a set the slot lacks reads 0).

/// The burning edge's wave: the alpha in half turns of the game's pi, its width 5 + (5
/// softness)², a half turn of it shown from -pi / 2, and each end found by a ceil of a
/// thousandth.
static const float kEdgeSoftnessScale = 5.0;
static const float kEdgeWidthBase = 5.0;
static const float kEdgePi = 3.14;
static const float kEdgeHalfPi = 1.57;
static const float kEdgeThreeHalfPi = 4.71;
static const float kEdgeStep = 0.001;

/// The dissolve's burning edge, from the alpha before its brightness: the edge gradient's U
/// (x), and how much of the edge shows (y).
float2 vfxDissolveEdge(float alpha)
{
    float k = mat(AlphaDissolveEdgeSoftness) * kEdgeSoftnessScale;
    float x = powExp2(alpha * kEdgePi, mat(AlphaDissolveEdgeSoftness)) *
              (mad(k, k, kEdgeWidthBase) / mat(AlphaDissolveEdgeThickness)) + -kEdgeHalfPi;
    float u = (((1.0 - alpha) * 0.5) * (sin(x) + 1.0)) * ceil(mad(x, -1.0, kEdgeThreeHalfPi) * kEdgeStep);
    return float2(u, max(u, ceil(mad(x, -1.0, kEdgeHalfPi) * kEdgeStep)));
}

/// `vfx_actor_gBuffer_uber_lit_pbr_dissolveEdge`: the dithered form with a burning edge, whose
/// colour is read along its own gradient (90) and whose glow wins where brighter.
public struct VfxActorUberDissolveEdge<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxShape<N, D>(i, values, offset);
        float shaped = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float2 edge = vfxDissolveEdge(shaped);
        float2 gradient = vfxGradientClamp(v.gradient);
        float glow = max(mat(AlphaDissolveEdgeEmissiveMultiplier) * edge.y,
                         vfxGlow(vfxEmissiveMask(i, values), i.texcoord(D4_VFX_FRESNEL).x));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        colorUv = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? gradient : colorUv;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv).xyz;
        float3 edgeColor = sampleMapWith(vfx::edgeGradientMap, rampSampler, float2(edge.x, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        color = (edgeColor - color) * edge.y + color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);
        return vfxPbrTexSurface<D>(i, offset, recolored, saturate(mat(AlphaBrightnessGlobal) * (edge.x + shaped)), glow);
    }
};

/// The dithered `_vertexAnim` forms (`vfx_actor_gBuffer_uber_lit_pbr_[pbrTex_]vertexAnim`): the
/// vertex fresnel's emissive (x) and alpha (y), no fresnel colour, the normal's intensity and
/// Helltide's water.
public struct VfxActorUberAnim<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, P : IVfxPbrSource> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxShape<N, D>(i, values, offset);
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
