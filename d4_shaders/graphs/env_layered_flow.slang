// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `*_2layer_flowmap_blend_vertAnim_hatred`: the two-layer directional blend
// (d4EnvLayered2Tinted's graph) with layer 1 flowing along a flow map, as
// EnvLayered1Hatred's does; no metal texture, no HSV shift.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvLayered2Flow : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        typealias P = Layered2HatredProgram;
        float2 uv = P.maskUv(i);

        float4 mask = d4Sample(tex108, uv);
        float strokes = d4Sample(tex159, uv * mat(LayeredPaintstrokesTiling)).x;
        float edgeCurve = saturate((mask.x - 0.5) * 2.0);
        float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                               ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                                         (3.0 - edgeCurve * 2.0) + uv.y
                               : uv.y;
        float3 baseNormal = d4UnpackNormal(d4Sample(normal, float2(uv.x, distortedV)).xy);

        float2 uv2 = P.tile(P.layer2Uv(i, mat(LayeredTileableUvSwitchLayer2)),
                            float2(mat(Layer2UScale), mat(Layer2VScale)), mat(LayeredTiling2), i);
        float2 uv1 = P.tile(P.layer1Uv(i, mat(LayeredTileableUvSwitch)), float2(mat(Layer1UScale), mat(Layer1VScale)),
                            mat(LayeredTiling1), i);
        D4FlowPhases f = d4FlowPhases(uv, uv1, mat(FlowmapSpeed), mat(Layer1FlowPower));
        float4 albedo2 = d4Sample(tex13, uv2);
        float3 albedo1 = lerp(d4Sample(tex11, f.uvB).rgb, d4Sample(tex11, f.uvA).rgb, f.w);

        float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
        float facing2 = saturate(saturate(exp2(log2(saturate(
            (saturate(dot(mat(LayeredDirectionalVector2).xyz, d4ViewToWorld(d4TangentToView(baseNormal, i)))) +
             mat(LayeredDirectionalBias2)) * 2.0)))));
        float mask1B = mat(EnvDirectionalBlendMask1BInfluence) *
                           ((mask.z - 1.0) + floor(mat(EnvDirectionalBlendMask1BInvert)) * (mask.z * -2.0 + 1.0)) + 1.0;
        float blend = saturate(saturate(facing2 - saturate(mat(LayeredDirectionalHeightInvert2) * (height2 * -2.0 + 1.0) +
                                                           height2)) *
                               mat(LayeredDirectionalPower2)) * mask1B;

        float3 n1 = lerp(d4UnpackNormal(d4Sample(tex47, f.uvB).xy), d4UnpackNormal(d4Sample(tex47, f.uvA).xy), f.w);
        float3 n2 = d4UnpackNormal(d4Sample(tex48, uv2).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 nxy = (n1.xy + baseNormal.xy) + blend * (n2.xy - n1.xy) - strength * baseNormal.xy;
        float nz = ((n1.z - baseNormal.z) + blend * (n2.z - n1.z)) * strength + baseNormal.z;
        float3 surfaceNormal = normalize(float3(nxy, nz));

        float edge = d4SmoothScaled(
            saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
            mat(LayeredEdgeColorOpacity));
        float cavity = d4SmoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                               (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                      mat(LayeredCavityColorOpacity));
        float3 color = lerp(albedo1, albedo2.rgb, blend);
        color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
        color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
        float directional = d4FacingMask(float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY),
                                                mat(LayeredDirectionalVectorZ)),
                                         d4ViewToWorld(d4TangentToView(surfaceNormal, i)), mat(LayeredDirectionalBias),
                                         mat(LayeredDirectionalPower)) *
                            mat(LayeredDirectionalOpacity);
        color = saturate(mat(EnvUseDirectionalColor) > 0.5 ? lerp(color, mat(LayeredDirectionalColor).xyz, directional)
                                                            : color);

        float3 world = d4WorldPosition(i);
        float3 geometryNormal = d4ViewToWorld(i.viewNormal());
        float size = mat(EnvWorldSceneDyeSize);
        bool top = abs(geometryNormal.z) > 0.400000006;
        float dyeV = top ? size * world.x : world.z * 0.100000001 * size;
        float dyeU = -(top ? size * world.y
                           : (abs(geometryNormal.y) >= 0.699999988 ? size * world.x : size * world.y) * 0.800000012);
        float2 dyeMaskUv = lerp(P.dyeMaskUv(i), float2(dyeU, dyeV), mat(EnvWorldDyeUseMaskWorldUVs));
        float dyeBlend = d4FacingMask(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), geometryNormal,
                                      mat(EnvWorldDyeBlendBias), mat(EnvWorldDyeBlendPower)) *
                         mat(EnvWorldDyeBlendOpacity) * d4Sample(worldDyeMask, dyeMaskUv).x;
        if (mat(EnvWorldDyeActive) > 0.5)
            color = lerp(color, d4Sample(worldDye, float2(dyeU, dyeV)).rgb * color, dyeBlend);
        color = saturate(color * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float cavityCurve = saturate(mask.x * 2.0);
        float edgeRough = saturate(
            saturate(d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                             (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                    mat(LayeredEdgeRoughMultiplier)) +
                     d4SmoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                             (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                    mat(LayeredEdgeRoughMultiplier1))) +
            d4SmoothScaled(saturate(((2.0 - mask.y) - cavityCurve * cavityCurve * (3.0 - cavityCurve * 2.0) -
                                     mat(LayeredCavityRoughMin)) /
                                    (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                           mat(LayeredCavityRoughMultiplier)));
        float rough1 = lerp(d4Sample(tex112, f.uvB).x, d4Sample(tex112, f.uvA).x, f.w);
        float layerRough = mat(LayeredRoughnessMultiplier) * lerp(rough1, d4Sample(tex113, uv2).x, blend);
        float rough = lerp(layerRough, saturate(edgeRough + layerRough), edgeRough);

        float threshold = d4DitherThreshold(i.position().xy);
        float metal = (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0) +
                      (1.0 - mat(EnvMetalnessMaskLayer2) * blend) * mat(Metalness);

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(rough, mat(EnvRoughnessLerp));
        s.metal = saturate(saturate(metal) * 1.20000005);
        s.ao = mask.y;
        s.normal = surfaceNormal;
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = 0.0;
        return s;
    }
};
