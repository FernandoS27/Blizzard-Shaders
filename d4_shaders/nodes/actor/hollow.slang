// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow layer the heroes', monsters' and mounts' hollow graphs swipe in.

#include "prelude.slangh"

namespace diablo4::actor
{
/// The hollow layer at a pixel.
public struct HollowLayer
{
    /// The layer's UV, before each of its maps' own transform.
    public float2 uv;
    public float4 albedo;
    /// How much of the layer shows: the swiped mask times the albedo's alpha.
    public float amount;
    /// The offset the base maps take where the undistorted mask swipes.
    public float2 offset;
};

/// The swipe's falloff: smoothstep between the falloff's ends.
public float hollowSwipe(float mask)
{
    float swipe = saturate((mask - mat(HollowMaskSwipeFalloffMin)) /
                           (mat(HollowMaskSwipeFalloffMax) - mat(HollowMaskSwipeFalloffMin)));
    return saturate(smoothCurve(swipe));
}

/// The distortion map (at @p distortionUv) pushes the mask's, the layer's and the base
/// maps' UVs, each by its own strength; @p layerRow and @p albedoRow are the CBMatTex
/// rows of the layer's UV and its albedo.
public HollowLayer hollow(float2 uv0, float2 distortionUv, uint layerRow, uint albedoRow)
{
    float2 distortion = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, distortionUv).xy) *
                        float2(mat(UVDistortionGlobalUStrengthHollow), mat(UVDistortionGlobalVStrengthHollow)) *
                        mat(UVDistortionGlobalStrengthHollow);
    float bias = toSigned(mat(HollowMask));
    float maskStrength = mat(UVDistortionHollowMask), layerStrength = mat(UVDistortionHollowLayer);
    HollowLayer hollow;
    hollow.uv = matTexTransform(layerRow, mad(distortion, float2(layerStrength, layerStrength), uv0));
    hollow.albedo = sampleMap(actor::hollowAlbedoMap, matTexTransform(albedoRow, hollow.uv));
    hollow.amount = hollowSwipe(saturate(bias + sampleMap(actor::hollowMaskMap, mad(float2(maskStrength, maskStrength), distortion, uv0)).x)) *
                    hollow.albedo.w;
    hollow.offset = (distortion * mat(UVDistortionBaseLayerHollow)) * hollowSwipe(saturate(bias + sampleMap(actor::hollowMaskMap, uv0).x));
    return hollow;
}

/// hollow over base maps that stay put (no offset), its distortion map read through
/// @p distortionSampler.
public HollowLayer hollowOver(float2 uv0, float2 distortionUv, SamplerState distortionSampler, uint layerRow, uint albedoRow)
{
    float2 thrown = toSigned(sampleMapWith(actor::distortionMap, distortionSampler, distortionUv).xy) *
                    float2(mat(UVDistortionGlobalUStrengthHollow), mat(UVDistortionGlobalVStrengthHollow)) *
                    mat(UVDistortionGlobalStrengthHollow);
    float2 maskUv = mad(float2(mat(UVDistortionHollowMask)), thrown, uv0);
    HollowLayer hollow;
    hollow.uv = matTexTransform(layerRow, mad(thrown, float2(mat(UVDistortionHollowLayer)), uv0));
    hollow.albedo = sampleMap(actor::hollowAlbedoMap, matTexTransform(albedoRow, hollow.uv));
    hollow.amount = hollowSwipe(saturate(toSigned(mat(HollowMask)) + sampleMap(actor::hollowMaskMap, maskUv).x)) *
                    hollow.albedo.w;
    hollow.offset = float2(0.0, 0.0);
    return hollow;
}
} // namespace diablo4::actor
