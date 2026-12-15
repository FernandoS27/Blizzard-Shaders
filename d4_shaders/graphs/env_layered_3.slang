// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's three-layer directional blend without its second layer
// (`scene_def_gbuff_layered_3_directional_blend_skipLayer2`): the one-layer
// blend's layer, and a third (tex15 albedo, tex49 normal, tex114 roughness)
// where the base normal faces the directional colour's vector.

implementing d4_shaders;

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
public struct EnvLayered3SkipLayer2 : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        float4 mask = d4Sample(tex108, uv);
        float strokes = d4Sample(tex159, mat(LayeredPaintstrokesTiling) * uv).x;
        float edgeCurve = saturate((mask.x - 0.5) * 2.0);
        float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                               ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                                         (3.0 - edgeCurve * 2.0) + uv.y
                               : uv.y;
        float3 b = d4UnpackNormal(d4Sample(normal, float2(uv.x, distortedV)).xy);
        float3 worldBase = d4ViewToWorld(d4TangentToView(b, i));

        float2 uv1 = d4Layer1Uv(uv, i.texcoord8().xy);
        float2 uv2 = d4LayerTile(d4LayerUv(mat(LayeredTileableUvSwitch), uv, i.texcoord8().xy),
                                 float2(mat(Layer2UScale), mat(Layer2VScale)), mat(LayeredTiling2));
        float2 uv3 = float2(mat(Layer3UScale), mat(Layer3VScale)) * uv;

        float facing2 = saturate(saturate(exp2(log2(saturate(
            (saturate(dot(mat(LayeredDirectionalVector2).xyz, worldBase)) + mat(LayeredDirectionalBias2)) * 2.0)))));
        float height2 = d4Sample(tex13, uv2).w * mat(LayeredDirectionalHeightIntensity2);
        float blend2 = saturate(saturate(facing2 - saturate(mat(LayeredDirectionalHeightInvert2) * (height2 * -2.0 + 1.0) +
                                                            height2)) *
                                mat(LayeredDirectionalPower2));
        float mask1B = mat(EnvDirectionalBlendMask1BInfluence) *
                           ((mask.z - 1.0) + floor(mat(EnvDirectionalBlendMask1BInvert)) * (mask.z * -2.0 + 1.0)) + 1.0;
        float blend3 =
            d4FacingMask(float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY), mat(LayeredDirectionalVectorZ)),
                         worldBase, mat(LayeredDirectionalBias), mat(LayeredDirectionalPower)) *
            mat(LayeredDirectionalOpacity) * mask1B;

        float3 n1 = d4UnpackNormal(d4Sample(tex47, uv1).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float3 n12 = normalize(float3((b.xy + n1.xy) - strength * b.xy, strength * (n1.z - b.z) + b.z));
        float3 n3 = d4UnpackNormal(d4Sample(tex49, uv3).xy);
        float3 onBase = normalize(float3(n3.xy * b.z + n3.z * b.xy, n3.z * b.z));
        float3 surfaceNormal = normalize(lerp(n12, lerp(onBase, n3, mat(EnvNormal3Blend)), blend3));

        float edge = d4SmoothScaled(
            saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
            mat(LayeredEdgeColorOpacity));
        float cavity = d4SmoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                               (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                      mat(LayeredCavityColorOpacity));
        float3 color = lerp(d4Sample(tex11, uv1).rgb, mat(LayeredEdgeColor).xyz, edge);
        color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
        color = saturate(lerp(color, d4Sample(tex15, uv3).rgb, blend3));

        float cavityCurve = saturate(mask.x * 2.0);
        float edgeRough = saturate(
            d4SmoothScaled(saturate(((2.0 - mask.y) - cavityCurve * cavityCurve * (3.0 - cavityCurve * 2.0) -
                                     mat(LayeredCavityRoughMin)) /
                                    (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                           mat(LayeredCavityRoughMultiplier)) +
            saturate(d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                             (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                    mat(LayeredEdgeRoughMultiplier)) +
                     d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                             (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                    mat(LayeredEdgeRoughMultiplier1))));
        float layerRough = mat(LayeredRoughnessMultiplier) * d4Sample(tex112, uv1).x;
        float rough = lerp(lerp(layerRough, saturate(layerRough + edgeRough), edgeRough), d4Sample(tex114, uv3).x, blend3);
        float metalness = (1.0 - mat(EnvMetalnessMaskLayer2) * blend2) *
                          (mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness));

        D4Surface s;
        s.albedo = d4Helltide(saturate(mat(EnvAlbedoBrightness) * color));
        s.roughness = d4RoughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
        s.metal = saturate(saturate(lerp(metalness, mat(EnvMetalness3), blend3)) * 1.20000005);
        s.ao = saturate(lerp(1.0, mask.y, mat(EnvAOFromMask1Influence)));
        s.normal = surfaceNormal;
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 0.0;
        return s;
    }
};
