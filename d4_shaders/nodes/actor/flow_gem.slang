// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The flowing gem's noise, gradient and base, which items, heroes and mounts share.

#include "prelude.slangh"

/// The area control's falloff.
public static const float kFlowGemAreaFalloff = 3.0;

/// The flowing gem's noise: two noises (@p uvNoise1Base and @p uvNoise2Base, the bases of their UVs),
/// distorted by 105 (at @p uvDistort), each offset along the view by the bump height.
float flowGemNoise(float2 uvDistort, float2 uvNoise1Base, float2 uvNoise2Base, float3 viewPos, float3 geomNormal,
                   float4 tangent, float gDotV)
{
    float2 distortion =
        toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler,
                               matTexTransform(D4_MATTEX_GEM_DISTORTION, uvDistort)).xy);
    float facing = (exp2(log2(1.0 - gDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
    float2 lean = float2((mat(UVDistortion1UStrength) * distortion.x) * mat(UVDistortionGlobalStrength),
                         (mat(UVDistortion1VStrength) * distortion.y) * mat(UVDistortionGlobalStrength));
    float bump = mat(BumpHeight) - 0.5;
    float offset2 = bump * (mat(Noise2BumpOffset) * facing), offset1 = bump * (mat(Noise1BumpOffset) * facing);
    float3 tanView = tangentView(-viewPos, geomNormal, tangent);
    float invLenView = rsqrt(dot(tanView, tanView));
    float2 uvNoise2 = float2((uvNoise2Base.x + mat(UVDistortionNoise4Strength) * lean.x) + (offset2 * tanView.x) *
                             invLenView,
                             (uvNoise2Base.y + mat(UVDistortionNoise4Strength) * lean.y) - (offset2 * tanView.y) *
                                 invLenView);
    float2 uvNoise1 = float2((mat(UVDistortionNoise3Strength) * lean.x + uvNoise1Base.x) + (offset1 * tanView.x) *
                             invLenView,
                             (mat(UVDistortionNoise3Strength) * lean.y + uvNoise1Base.y) - (offset1 * tanView.y) *
                                 invLenView);
    return saturate((sampleMapWith(actor::alphaNoise4Map, uvNoiseSampler, uvNoise2).x * mat(AlphaNoiseMultiplier)) *
                    sampleMapWith(actor::alphaNoise3Map, uvNoiseSampler, uvNoise1).x);
}

/// The gem's colour gradient by its noise, in the flow's area: up from the start height
/// over the range.
float3 flowGemGradient(float alphaNoise, float4 obj)
{
    float flow = saturate(mat(FlowPositionRange) - abs(obj.z - mat(EnvStartPositionZ))) / mat(FlowPositionRange);
    float area = matOn(FlowGemEnableAreaControl) ? saturate(flow / ((1.0 - flow) * kFlowGemAreaFalloff + 1.0)) : 1.0;
    return area * saturate(sampleMap(actor::gemGradientMap, float2(alphaNoise, mat(ColorGradientV))).xyz);
}

/// The gem over the albedo where its mask is: the gradient, and the translucency map by
/// the fresnel.
float3 flowGemBase(float3 albedo, float gemMask, float3 gradient, float translucency, float fresnel)
{
    float3 transColor = (translucency * fresnel) * mat(GemTranslucencyColor).xyz * mat(TranslucencyAlbedoMultiplier);
    float3 gem = saturate((mat(ColorIntensity) * albedo + transColor) + mat(ColorNoiseMultiplier) * gradient);
    return lerp(albedo, gem, gemMask);
}
