// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' two-layer directional blend over the terrain's virtual texture
// (`prop_def_gbuff_layered_2_directional_blend_vtex`): the terrain's program
// with layer 1 on the first two UV sets and no HSV shift.

#include "prelude.slangh"
__include "graphs/env/layered/two_dir";

public struct EnvLayered2VtexProp : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Layered2Layout sets = Layered2Layout.plain(i);
        float2 uv = sets.mask;
        float4 mask = sampleMap(env::layeredMaskMap, uv);
        float3 baseNormal = unpackNormal(sampleMap(normal, env::paintstrokeUv(uv, mask.x)).xy);
        float2 uv1 = mat(LayeredTiling1) * float2(mat(Layer1UScale), mat(Layer1VScale)) *
                     sets.layer1(mat(LayeredTileableUvSwitch));

        // The virtual texture: the mip from its UV's footprint, the two around it blended.
        bool vtexOn = appearance::virtualTexture().w > 0.0;
        float2 vtUv = saturate(mul(float2x4(appearance::virtualTextureU(), appearance::virtualTextureV()), float4(i.viewPosition(), 1.0)));
        float2 scaled = vtUv * appearance::virtualTexture().xy;
        float2 g = scene::gradientScale();
        float2 dx = g.x * ddxCoarse(scaled), dy = g.y * ddyCoarse(scaled);
        float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
        float mipBlend = frac(lod);
        env::VirtualTexel fine = env::virtualTexel(vtUv, trunc(lod)), coarse = env::virtualTexel(vtUv, trunc(lod) + 1.0);

        // It shows where the base normal faces its direction, above its height.
        float height2 = mat(LayeredDirectionalHeightIntensity2);
        float facing2 = env::layer2Facing(viewToWorld(tangentToView(baseNormal, i)));
        float mask1B = env::directionalMask1B(mask.z);
        float blend = env::layer2Blend(facing2, height2) * mask1B;

        // Its normal, from world to tangent space, over layer 1's and the base's.
        float3 vn = mul((float3x3)scene::view(), env::cacheNormal(lerp(fine.normal(), coarse.normal(), mipBlend)));
        float3 tanView = viewToTangent(vn, i);
        float3 n1 = unpackNormal(sampleMap(env::layer1NormalMap, uv1).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 nxy = (n1.xy + baseNormal.xy) + blend * (tanView.xy - n1.xy) - strength * baseNormal.xy;
        float nz = ((n1.z - baseNormal.z) + blend * (tanView.z - n1.z)) * strength + baseNormal.z;
        float3 viewNormal = tangentToView(vtexOn ? normalize(float3(nxy, nz)) : baseNormal, i);

        float3 color1 = sampleMap(env::layer1AlbedoMap, uv1).rgb;
        float3 vtColor = lerp(env::cacheAlbedo(fine.albedo()), env::cacheAlbedo(coarse.albedo()), mipBlend);
        float3 color = vtexOn ? lerp(color1, vtColor, blend) : color1;
        float directional = env::directionalAmount(viewToWorld(viewNormal));
        color = saturate(matOn(EnvUseDirectionalColor) ? lerp(color, mat(LayeredDirectionalColor).xyz, directional) : color);
        color = saturate(mat(EnvAlbedoBrightness) * color);
        color = helltideDesaturate(color);

        float rough1 = sampleMap(env::layer1RoughnessMap, uv1).x;
        float rough = vtexOn ? lerp(rough1, lerp(fine.roughMetal().x, coarse.roughMetal().x, mipBlend), blend) : rough1;
        float metal1 = matOn(EnvUseMetalnessTexture) ? sampleMap(metal, uv1).x : mat(Metalness);
        float metalValue = (vtexOn ? lerp(metal1, lerp(fine.roughMetal().y, coarse.roughMetal().y, mipBlend), blend) : metal1) +
                           (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0);
        float flags = vtexOn ? blend * ((fine.flagsAo().x - 0.5) + mipBlend * (coarse.flagsAo().x - fine.flagsAo().x)) + 0.5 : 0.5;
        float ao = vtexOn ? blend * ((fine.flagsAo().y - mask.y) + mipBlend * (coarse.flagsAo().y - fine.flagsAo().y)) + mask.y
                          : mask.y;

        float threshold = ditherThreshold(i.position().xy);
        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(rough, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetalOver(boostedMetal(saturate(metalValue)), saturate(flags));
        s.ao = saturate(lerp(1.0, ao, mat(EnvAOFromMask1Influence)));
        s.normal = viewNormal;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = 0.0;
        return s;
    }
};
