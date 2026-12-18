// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_blendheight` (V5 round 4, layer 22): the material's maps and a second
// layer's (albedo with its height, normal, roughness, metal) shared by height, the occlusion
// map's red the mask between them.

#include "prelude.slangh"

namespace diablo4::env
{
/// A height's floor before it weighs its layer.
static const float kBlendHeightFloor = 1e-4;

/// The base's and the layer's shares of a height blend: each height (at least
/// kBlendHeightFloor) by its side of @p mask, the lower one fading out within a unit of the
/// higher.
float2 heightShares(float baseHeight, float layerHeight, float mask)
{
    float layer = max(layerHeight, kBlendHeightFloor) * mask;
    float base = max(baseHeight, kBlendHeightFloor) * (1.0 - mask);
    float top = max(base, layer);
    float keptBase = (1.0 - saturate(top - base)) * base;
    float keptLayer = (1.0 - saturate(top - layer)) * layer;
    float inv = 1.0 / (keptBase + keptLayer);
    return float2(inv * keptBase, keptLayer * inv);
}
} // namespace diablo4::env

/// The blend's sets: the base's (TEXCOORD8.xy), the layer's (8.zw), the mask's (7.xy).
struct BlendHeightUvs
{
    float2 base, layer, mask;

    __init(Interpolants i)
    {
        split(i.texcoord8(), base, layer);
        mask = i.texcoord7().xy;
    }
};

/// The blend by height, each height the albedo's alpha by its scale and offset. No occlusion,
/// no glow; the fade's dither keeps the pixel.
public struct EnvSoftBlendHeight : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BlendHeightUvs uv = BlendHeightUvs(i);
        float4 layerAlbedo = sampleMap(env::layer1AlbedoMap, uv.layer);
        float4 baseAlbedo = sampleMap(albedo, uv.base);
        float mask = sampleMap(ao, uv.mask).x;
        float2 share = env::heightShares(baseAlbedo.w * mat(Scale) + mat(Offset),
                                         layerAlbedo.w * mat(Scale1) + mat(Offset1), mask);
        float3 layerNormal = unpackNormal(sampleMap(env::layer1NormalMap, uv.layer).xy);
        float3 baseNormal = unpackNormal(sampleMap(normal, uv.base).xy);

        Surface s;
        s.albedo = baseAlbedo.xyz * share.x + layerAlbedo.xyz * share.y;
        s.normal = baseNormal * share.x + layerNormal * share.y;
        s.roughness = sampleMap(roughness, uv.base).x * share.x + sampleMap(env::layer1RoughnessMap, uv.layer).x * share.y;
        s.metal = sampleMap(metal, uv.base).x * share.x + sampleMap(env::layer1MetalMap, uv.layer).x * share.y;
        s.ao = 1.0;
        s.emission = 0.0;
        s.coverage = fadeKept(i) ? 1.0 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};
