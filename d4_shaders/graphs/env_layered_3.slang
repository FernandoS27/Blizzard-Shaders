// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's three-layer directional blend without its second layer
// (`scene_def_gbuff_layered_3_directional_blend_skipLayer2`): the one-layer
// blend's layer, and a third (tex15 albedo, tex49 normal, tex114 roughness)
// where the base normal faces the directional colour's vector.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifdef D4_VK_BINDINGS
#define D4_LAYER3_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_LAYER3_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex114
#define D4_T_tex114 t0
#endif
/// The third layer's roughness.
D4_LAYER3_ROLE(114)

/// The maps in TEXCOORD7.xy, the layers' second set in TEXCOORD8.xy; the third
/// layer untiled. The second layer is left with its height (tex13's w), which
/// still masks the metal; the third layer's normal is laid on the base's and
/// blended towards its own by EnvNormal3Blend.
public struct EnvLayered3SkipLayer2 : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float4 mask = sampleMap(tex108, uv);
        float3 b = unpackNormal(sampleMap(normal, env::paintstrokeUv(uv, mask.x)).xy);
        float3 worldBase = viewToWorld(tangentToView(b, i));

        float2 uv1 = env::layer1Uv(uv, i.texcoord8().xy);
        float2 uv2 = env::layerTile(env::layerUv(mat(LayeredTileableUvSwitch), uv, i.texcoord8().xy),
                                 float2(mat(Layer2UScale), mat(Layer2VScale)), mat(LayeredTiling2));
        float2 uv3 = float2(mat(Layer3UScale), mat(Layer3VScale)) * uv;

        float facing2 = env::layer2Facing(worldBase);
        float height2 = sampleMap(tex13, uv2).w * mat(LayeredDirectionalHeightIntensity2);
        float blend2 = env::layer2Blend(facing2, height2);
        float mask1B = env::directionalMask1B(mask.z);
        float blend3 = env::directionalAmount(worldBase) * mask1B;

        float3 n1 = unpackNormal(sampleMap(tex47, uv1).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float3 n12 = normalize(float3((b.xy + n1.xy) - strength * b.xy, strength * (n1.z - b.z) + b.z));
        float3 n3 = unpackNormal(sampleMap(tex49, uv3).xy);
        float3 onBase = normalize(float3(n3.xy * b.z + n3.z * b.xy, n3.z * b.z));
        float3 surfaceNormal = normalize(lerp(n12, lerp(onBase, n3, mat(EnvNormal3Blend)), blend3));

        float edge = smoothScaled(
            saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
            mat(LayeredEdgeColorOpacity));
        float cavity = smoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                               (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                      mat(LayeredCavityColorOpacity));
        float3 color = lerp(sampleMap(tex11, uv1).rgb, mat(LayeredEdgeColor).xyz, edge);
        color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
        color = saturate(lerp(color, sampleMap(tex15, uv3).rgb, blend3));

        float cavityCurve = saturate(mask.x * 2.0);
        float edgeRough = saturate(
            smoothScaled(saturate(((2.0 - mask.y) - smoothCurve(cavityCurve) -
                                     mat(LayeredCavityRoughMin)) /
                                    (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                           mat(LayeredCavityRoughMultiplier)) +
            saturate(smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                             (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                    mat(LayeredEdgeRoughMultiplier)) +
                     smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                             (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                    mat(LayeredEdgeRoughMultiplier1))));
        float layerRough = mat(LayeredRoughnessMultiplier) * sampleMap(tex112, uv1).x;
        float rough = lerp(lerp(layerRough, saturate(layerRough + edgeRough), edgeRough), sampleMap(tex114, uv3).x, blend3);
        float metalness = (1.0 - mat(EnvMetalnessMaskLayer2) * blend2) *
                          (mat(EnvUseMetalnessTexture) > 0.5 ? sampleMap(metal, uv1).x : mat(Metalness));

        Surface s;
        s.albedo = env::helltide(saturate(mat(EnvAlbedoBrightness) * color));
        s.roughness = roughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(saturate(lerp(metalness, mat(EnvMetalness3), blend3)));
        s.ao = saturate(lerp(1.0, mask.y, mat(EnvAOFromMask1Influence)));
        s.normal = surfaceNormal;
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 0.0;
        return s;
    }
};
