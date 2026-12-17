// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The thin translucency and its tint, which banners, glass, candles and the cinematics' cloth
// share.

#include "prelude.slangh"

namespace diablo4::env
{
/// A map's UV: the main set, or the map's own transformed set where
/// StandardTextureUVType is not 0.
float2 standardUv(float2 main, float2 own) { return mat(StandardTextureUVType) == UvSet.First ? main : own; }

/// The targets' w for light passing through a surface where @p on: a colour
/// (gamma 1/2.2, x and z in 4 bits over a fixed thickness and strength), and
/// RT1.w a third where it is on.
float4 thinTranslucency(bool on, float3 color)
{
    float4 w = float4(0.0, 0.0, 0.0, 0.0);
    if (on)
        w = gbuffer::translucencyLanes(color);
    w.y = (on ? 1.0 : 0.0) * gbuffer::kShadingIdStep;
    return w;
}

/// How bright a translucency map must be to let light through: its luma's gain and
/// the floor that gain must reach.
static const float kTranslucentLumaGain = 30.0, kTranslucentFloor = 0.1;
/// The luma's share of TranslucencyColor where the colour is not the map's.
static const float kTranslucentLumaTint = 3.0;
/// The thickness and the strength in 4 bits: their log2's tops (from -1) and those
/// ranges' scales into 0..15.
static const float kThicknessLogMax = 6.0, kStrengthLogMax = 3.0;
static const float kThicknessSteps = 2.1428573, kStrengthSteps = 3.75;

/// thinTranslucency where the translucency map @p map is bright enough.
float4 thinTranslucency(float4 map, float3 color)
{
    return thinTranslucency((saturate(lumaRec709(map.rgb) * kTranslucentLumaGain) < kTranslucentFloor ? 0.0 : 1.0) > 0.5,
                            color);
}

/// The translucency map @p map's tint: its colour where ColorFromTranslucency is
/// on, else TranslucencyColor by three times its luma.
float3 translucencyTint(float4 map)
{
    float luma = lumaRec709(map.rgb);
    return matOn(ColorFromTranslucency) ? map.rgb : mat(TranslucencyColor).xyz * (luma * kTranslucentLumaTint);
}

/// The physical translucency's targets' w, its colour map read at @p uv.
public float4 layered2Translucency(Surface s, float2 uv)
{
    float3 tint = gammaEncode(lerp(sampleMap(translucencyMap, uv).rgb, s.albedo, mat(UseAlbedoAsTranslucencyColor)) *
                          mat(TranslucencyTintColor).xyz);
    // scene::daylight() [inferred]: how far it is day, between the night and day strengths.
    float strength = mat(TranslucencyScaleFactor) *
                     lerp(mat(TranslucencyFactorNight), mat(TranslucencyFactorDay), scene::daylight());
    return float4(
        round((min(max(log2(mat(TranslucencyThickness)), -1.0), kThicknessLogMax) + 1.0) * kThicknessSteps) * kByteStep +
            gbuffer::byteTop4(tint.x),
        gbuffer::kShadingIdStep, tint.y,
        round((min(max(log2(strength), -1.0), kStrengthLogMax) + 1.0) * kStrengthSteps) * kByteStep + gbuffer::byteTop4(tint.z));
}

/// The targets' w for light passing through glass and gems: @p tint (gamma
/// 2.2) in four bits each of RT0.w and RT3.w over fixed low bits, its green in
/// RT2.w; RT1.w 0.
float4 clearLight(float3 tint)
{
    return gbuffer::translucencyLanesLit(tint);
}
} // namespace diablo4::env
