// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The terrain's two-layer directional blend over a virtual texture
// (`scene_def_gbuff_layered_2_directional_blend_vtex`): the second layer is the
// terrain's virtual texture, read through its page table at two mips and
// blended between them.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

#ifndef D4_S_pageSampler
#define D4_S_pageSampler s0
#endif
#ifndef D4_S_cacheSampler
#define D4_S_cacheSampler s0
#endif
/// The samplers the page table (tex154) and the caches are read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_pageSampler, 2)]]
#endif
SamplerState pageSampler : register(D4_S_pageSampler);
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_cacheSampler, 2)]]
#endif
SamplerState cacheSampler : register(D4_S_cacheSampler);

/// The virtual texture's caches at one mip: albedo (tex155, YCoCg), the world
/// normal (tex156), roughness and metalness (tex157), and the G-buffer's flag
/// bits and occlusion (tex231).
struct D4VirtualTexel
{
    float4 albedo;
    float2 normal, roughMetal, flagsAo;
}

float4 d4CacheTexel(Texture2D<float4> cache, float2 at)
{
    uint width, height, levels;
    cache.GetDimensions(0, width, height, levels);
    return cache.SampleLevel(cacheSampler, at / float2(width, height), 0.0);
}

/// @p uv (0..1 over the terrain) at mip @p mip: the page table places the
/// page's tile in the caches, inside its border.
D4VirtualTexel d4VirtualTexel(float2 uv, float mip)
{
    uint packed = asuint(d4VirtualTexture().z);
    float tile = float(packed & 65535u), border = float(packed >> 16);
    uint width, height, levels;
    tex154.GetDimensions(0, width, height, levels);
    float2 pages = float2(width, height) / exp2(mip);
    float2 at = pages * uv;
    float4 page = tex154.SampleLevel(pageSampler, (trunc(at) + 0.5) / pages, mip);
    float2 within = frac(at / exp2(page.z * 255.0 - mip));
    float2 cache = (tile * 255.0 * page.xy + border) + float2(within.x, 1.0 - within.y) * (tile - border * 2.0);

    D4VirtualTexel texel;
    texel.albedo = d4CacheTexel(tex155, cache);
    texel.normal = d4CacheTexel(tex156, cache).xy;
    texel.roughMetal = d4CacheTexel(tex157, cache).xy;
    texel.flagsAo = d4CacheTexel(tex231, cache).xy;
    return texel;
}

float3 d4CacheAlbedo(float4 texel)
{
    float chromaScale = 1.0 / (texel.z * 31.875 + 1.0);
    float co = chromaScale * (texel.x - 0.501960814), cg = chromaScale * (texel.y - 0.501960814);
    return d4GammaDecode(float3((co + texel.w) - cg, cg + texel.w, (texel.w - co) - cg));
}

/// The cache's world normal, an azimuthal projection of xy.
float3 d4CacheNormal(float2 encoded)
{
    float2 disc = encoded * 4.0 - 2.0;
    float lenSq = dot(disc, disc);
    float scale = sqrt(max(1.0 - lenSq * 0.25, 0.0));
    return float3(-(scale * disc.y), disc.x * scale, 1.0 - lenSq * 0.5);
}

/// Layer 1 tiled over a base normal map, the virtual texture laid on where the
/// base faces LayeredDirectionalVector2 (where the draw has one); a second
/// direction takes a colour, then the HSV shift. The texture's flag bits ride
/// in RT2.y below the metalness, so the graph packs it.
public struct EnvLayered2Vtex : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float4 mask = d4Sample(tex108, uv);
        float3 baseNormal = d4UnpackNormal(d4Sample(normal, d4PaintstrokeUv(uv, mask.x)).xy);
        float2 uv1 = mat(LayeredTiling1) * float2(mat(Layer1UScale), mat(Layer1VScale)) *
                     d4LayerUv(mat(LayeredTileableUvSwitch), i.texcoord8().zw, i.texcoord9().xy);

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        bool vtexOn = d4VirtualTexture().w > 0.0;
        float2 vtUv = saturate(mul(float2x4(d4VirtualTextureU(), d4VirtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * d4VirtualTexture().xy;
        float2 gradScale = d4GradientScale();
        float2 dx = gradScale.x * d4DdxCoarse(scaled), dy = gradScale.y * d4DdyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        D4VirtualTexel fine = d4VirtualTexel(vtUv, trunc(lod)), coarse = d4VirtualTexel(vtUv, trunc(lod) + 1.0);

        // It shows where the base normal faces its direction, above its height.
        float height2 = mat(LayeredDirectionalHeightIntensity2);
        float facing2 = d4Layer2Facing(d4ViewToWorld(d4TangentToView(baseNormal, i)));
        float mask1B = d4DirectionalMask1B(mask.z);
        float blend = d4Layer2Blend(facing2, height2) * mask1B;

        // Its normal, from world to tangent space, over layer 1's and the base's.
        float3 vtexViewN = mul((float3x3)d4View(), d4CacheNormal(lerp(fine.normal, coarse.normal, mipBlend)));
        float3 vtexTanN = d4ViewToTangent(vtexViewN, i);
        float3 layer1N = d4UnpackNormal(d4Sample(tex47, uv1).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 mixedXy = (layer1N.xy + baseNormal.xy) + blend * (vtexTanN.xy - layer1N.xy) - strength * baseNormal.xy;
        float mixedZ = ((layer1N.z - baseNormal.z) + blend * (vtexTanN.z - layer1N.z)) * strength + baseNormal.z;
        float3 viewNormal = d4TangentToView(vtexOn ? normalize(float3(mixedXy, mixedZ)) : baseNormal, i);

        float3 color1 = d4Sample(tex11, uv1).rgb;
        float3 vtColor = lerp(d4CacheAlbedo(fine.albedo), d4CacheAlbedo(coarse.albedo), mipBlend);
        float3 color = vtexOn ? lerp(color1, vtColor, blend) : color1;
        float directional = d4DirectionalAmount(d4ViewToWorld(viewNormal));
        color = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional) : color);
        float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        color = saturate(lerp(color, shifted, lerp(1.0, d4Sample(albedo, i.texcoord8().xy).w, mat(UseAlphaColorAsHSVMask))) *
                         mat(EnvAlbedoBrightness));
        color = d4HelltideDesaturate(color);

        float rough1 = d4Sample(tex112, uv1).x;
        float rough = vtexOn ? lerp(rough1, lerp(fine.roughMetal.x, coarse.roughMetal.x, mipBlend), blend) : rough1;
        float metal1 = mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness);
        float metalValue = (vtexOn ? lerp(metal1, lerp(fine.roughMetal.y, coarse.roughMetal.y, mipBlend), blend) : metal1) +
                           (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0);
        float flags = vtexOn ? blend * ((fine.flagsAo.x - 0.5) + mipBlend * (coarse.flagsAo.x - fine.flagsAo.x)) + 0.5 : 0.5;
        float ao = vtexOn ? blend * ((fine.flagsAo.y - mask.y) + mipBlend * (coarse.flagsAo.y - fine.flagsAo.y)) + mask.y
                          : mask.y;

        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(rough, mat(EnvRoughnessLerp));
        s.metal = d4EncodeMetalOver(d4BoostedMetal(saturate(metalValue)), saturate(flags));
        s.ao = saturate(lerp(1.0, ao, mat(EnvAOFromMask1Influence)));
        s.normal = viewNormal;
        s.emission = threshold <= 0.0 ? kD4GlowFloor : 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = 0.0;
        return s;
    }
};
