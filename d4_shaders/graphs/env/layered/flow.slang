// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `*_2layer_flowmap_blend_vertAnim_hatred`: the two-layer directional blend
// (env::layered2Tinted's graph) with layer 1 flowing along a flow map, as
// EnvLayered1Hatred's does; no metal texture, no HSV shift.

#include "prelude.slangh"
__include "graphs/env/layered/hatred";
__include "graphs/env/layered/one_dir";

public struct EnvLayered2Flow : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        typealias P = Layered2HatredProgram;
        Layered2Layout sets = P.uvs(i);
        float2 uv = P.maskUv(sets);

        float4 mask = sampleMap(env::layeredMaskMap, uv);
        float3 baseNormal = unpackNormal(sampleMap(normal, env::paintstrokeUv(uv, mask.x)).xy);

        float2 uv2 = P.tile(sets.layer2(mat(LayeredTileableUvSwitchLayer2)),
                            float2(mat(Layer2UScale), mat(Layer2VScale)), mat(LayeredTiling2), i);
        float2 uv1 = P.tile(sets.layer1(mat(LayeredTileableUvSwitch)), float2(mat(Layer1UScale), mat(Layer1VScale)),
                            mat(LayeredTiling1), i);
        env::FlowPhases f = env::flowPhases(uv, uv1, mat(FlowmapSpeed), mat(Layer1FlowPower));
        float4 albedo2 = sampleMap(env::layer2AlbedoMap, uv2);
        float3 albedo1 = lerp(sampleMap(env::layer1AlbedoMap, f.uvB).rgb, sampleMap(env::layer1AlbedoMap, f.uvA).rgb, f.w);

        float height2 = albedo2.w * mat(LayeredDirectionalHeightIntensity2);
        float facing2 = env::layer2Facing(viewToWorld(tangentToView(baseNormal, i)));
        float mask1B = env::directionalMask1B(mask.z);
        float blend = env::layer2Blend(facing2, height2) * mask1B;

        float3 n1 = lerp(unpackNormal(sampleMap(env::layer1NormalMap, f.uvB).xy), unpackNormal(sampleMap(env::layer1NormalMap, f.uvA).xy), f.w);
        float3 n2 = unpackNormal(sampleMap(env::layer2NormalMap, uv2).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 nxy = (n1.xy + baseNormal.xy) + blend * (n2.xy - n1.xy) - strength * baseNormal.xy;
        float nz = ((n1.z - baseNormal.z) + blend * (n2.z - n1.z)) * strength + baseNormal.z;
        float3 surfaceNormal = normalize(float3(nxy, nz));

        float edge = smoothScaled(
            saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
            mat(LayeredEdgeColorOpacity));
        float cavity = smoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                               (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                      mat(LayeredCavityColorOpacity));
        float3 color = lerp(albedo1, albedo2.rgb, blend);
        color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
        color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
        float directional = env::directionalAmount(viewToWorld(tangentToView(surfaceNormal, i)));
        color = saturate(matOn(EnvUseDirectionalColor) ? lerp(color, mat(LayeredDirectionalColor).xyz, directional)
                                                            : color);

        float3 world = worldPosition(i);
        float3 geometryNormal = viewToWorld(i.viewNormal());
        float2 dyeUv = env::layeredDyeUv(world, geometryNormal);
        float2 dyeMaskUv = lerp(sets.dyeMask, dyeUv, mat(EnvWorldDyeUseMaskWorldUVs));
        float dyeBlend = env::facingMask(float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)), geometryNormal,
                                      mat(EnvWorldDyeBlendBias), mat(EnvWorldDyeBlendPower)) *
                         mat(EnvWorldDyeBlendOpacity) * sampleMap(worldDyeMask, dyeMaskUv).x;
        if (matOn(EnvWorldDyeActive))
            color = lerp(color, sampleMap(worldDye, dyeUv).rgb * color, dyeBlend);
        color = saturate(color * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float cavityCurve = saturate(mask.x * 2.0);
        float edgeRough = saturate(
            saturate(smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                             (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                    mat(LayeredEdgeRoughMultiplier)) +
                     smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                             (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                    mat(LayeredEdgeRoughMultiplier1))) +
            smoothScaled(saturate(((2.0 - mask.y) - smoothCurve(cavityCurve) -
                                     mat(LayeredCavityRoughMin)) /
                                    (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                           mat(LayeredCavityRoughMultiplier)));
        float rough1 = lerp(sampleMap(env::layer1RoughnessMap, f.uvB).x, sampleMap(env::layer1RoughnessMap, f.uvA).x, f.w);
        float layerRough = mat(LayeredRoughnessMultiplier) * lerp(rough1, sampleMap(env::layer2RoughnessMap, uv2).x, blend);
        float rough = lerp(layerRough, saturate(edgeRough + layerRough), edgeRough);

        float threshold = ditherThreshold(i.position().xy);
        float metal = (mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0) +
                      (1.0 - mat(EnvMetalnessMaskLayer2) * blend) * mat(Metalness);

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(rough, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(saturate(metal));
        s.ao = mask.y;
        s.normal = surfaceNormal;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = 0.0;
        return s;
    }
};
