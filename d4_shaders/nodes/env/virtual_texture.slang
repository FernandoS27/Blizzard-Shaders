// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The virtual texture: a texel of its page table and the cache's albedo and normal.

#include "prelude.slangh"

namespace diablo4::env
{
/// A byte's top value, which the page table's unorm fields are scaled back by.
static const float kByteMax = 255.0;
/// The YCoCg chroma's scale range and its mid-grey (128 / 255).
static const float kChromaRange = 31.875, kChromaMid = 0.5019608;


float4 cacheTexel(Texture2D<float4> cache, float2 at)
{
    uint width, height, levels;
    cache.GetDimensions(0, width, height, levels);
    return cache.SampleLevel(cacheSampler, at / float2(width, height), 0.0);
}

/// The virtual texture's caches at one mip, each read only where a program reads it (the game's
/// declare only those): albedo (YCoCg), the world normal, roughness and metalness, and the
/// G-buffer's flag bits and occlusion.
struct VirtualTexel
{
    float2 at;
    float4 albedo() { return cacheTexel(albedoCacheMap, at); }
    float2 normal() { return cacheTexel(normalCacheMap, at).xy; }
    float2 roughMetal() { return cacheTexel(roughMetalCacheMap, at).xy; }
    float2 flagsAo() { return cacheTexel(flagsAoCacheMap, at).xy; }
}

/// @p uv (0..1 over the terrain) at mip @p mip: the page table places the
/// page's tile in the caches, inside its border.
VirtualTexel virtualTexel(float2 uv, float mip)
{
    uint packed = asuint(appearance::virtualTexture().z);
    float tile = float(packed & 65535u), border = float(packed >> 16);
    uint width, height, levels;
    pageTableMap.GetDimensions(0, width, height, levels);
    float2 pages = float2(width, height) / exp2(mip);
    float2 at = pages * uv;
    float4 page = pageTableMap.SampleLevel(pageSampler, (trunc(at) + 0.5) / pages, mip);
    float2 within = frac(at / exp2(page.z * kByteMax - mip));
    float2 cache = (tile * kByteMax * page.xy + border) + float2(within.x, 1.0 - within.y) * (tile - border * 2.0);

    VirtualTexel texel;
    texel.at = cache;
    return texel;
}

float3 cacheAlbedo(float4 texel)
{
    float chromaScale = 1.0 / (texel.z * kChromaRange + 1.0);
    float co = chromaScale * (texel.x - kChromaMid), cg = chromaScale * (texel.y - kChromaMid);
    return gammaDecode(float3((co + texel.w) - cg, cg + texel.w, (texel.w - co) - cg));
}

/// The cache's world normal, an azimuthal projection of xy.
float3 cacheNormal(float2 encoded)
{
    float2 disc = encoded * 4.0 - 2.0; // formula
    float lenSq = dot(disc, disc);
    float scale = sqrt(max(1.0 - lenSq * 0.25, 0.0)); // formula
    return float3(-(scale * disc.y), disc.x * scale, 1.0 - lenSq * 0.5);
}
} // namespace diablo4::env
