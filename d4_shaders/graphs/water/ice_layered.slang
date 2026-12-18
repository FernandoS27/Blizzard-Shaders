// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_ice_parallax_B`: the two-layer blend (graphs/env/layered/two_dir.slang) whose
// second layer is ice: the scene behind it, refracted by the base normal map, tinted between
// Background Color and Color by the ice map's sum, laid where the base normal faces away from
// layer 2's direction. It covers what is under it.

#include "prelude.slangh"
__include "graphs/env/scene/variants";

/// The mask and the base normal on uv0 (TEXCOORD7), the layers' second set (TEXCOORD8), the
/// ice map's (TEXCOORD9).
struct WaterIceLayeredUvs
{
    float2 mask, second, ice;

    __init(Interpolants i)
    {
        mask = i.texcoord7().xy;
        second = i.texcoord8().xy;
        ice = i.texcoord9().xy;
    }
};

/// The colour, roughness and normal of the layered ice; RT2.z is the mask's occlusion. The ice
/// layer's roughness is scaled between EnvRoughnessModifierInner and Outter by the vertex fresnel,
/// and the colour turns to EnvFresnelColor there.
public struct WaterIceLayered : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        WaterIceLayeredUvs sets = WaterIceLayeredUvs(i);
        float4 mask = sampleMap(env::layeredMaskMap, sets.mask);
        float3 baseNormal = unpackNormal(sampleMap(normal, env::paintstrokeUv(sets.mask, mask.x)).xy);
        float3 baseView = tangentToView(baseNormal, i);
        float fresnel = env::gemFresnel(i).env;

        // The layers: the first on the set, the ice tiled by its tiling first.
        float2 uv = env::layerUv(mat(LayeredTileableUvSwitch), sets.mask, sets.second);
        float2 uvIce = float2((mat(LayeredTiling2) * mat(Layer2UScale)) * uv.x, (mat(LayeredTiling2) * mat(Layer2VScale)) * uv.y);
        float2 uv1 = float2(mat(Layer1UScale) * uv.x, mat(Layer1VScale) * uv.y) * mat(LayeredTiling1);
        float facing2 = env::layer2Facing(viewToWorld(baseView));
        float ice = 1.0 - facing2;

        // The ice's colour: the refracted scene under the tint by the ice map's sum, and the tint
        // over both by RefractionBufferAlpha.
        float iceMask = saturate(dot(sampleMap(env::layer2AlbedoMap, sets.ice).rgb, float3(1.0, 1.0, 1.0)));
        float3 tint = lerp(mat(BackgroundColor).xyz, mat(Color).xyz, iceMask);
        float2 screen = water::refractedUv(water::screenUv(i), baseView, i.viewPosition().z);
        float3 seen = lerp(water::refracted(screen), tint, iceMask);
        float3 iceColor = lerp(seen, tint, mat(RefractionBufferAlpha));

        // The normals as layered2's, the ice for the second layer.
        float3 n1 = unpackNormal(sampleMap(env::layer1NormalMap, uv1).xy);
        float3 n2 = unpackNormal(sampleMap(env::layer2NormalMap, uvIce).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 nxy = (n1.xy + baseNormal.xy) + (n2.xy - n1.xy) * ice - strength * baseNormal.xy;
        float nz = strength * ((n1.z - baseNormal.z) + (n2.z - n1.z) * ice) + baseNormal.z;

        float edge = smoothScaled(
            saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
            mat(LayeredEdgeColorOpacity));
        float cavity = smoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                             (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                    mat(LayeredCavityColorOpacity));
        float3 color = lerp(sampleMap(env::layer1AlbedoMap, uv1).rgb, iceColor, ice);
        color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
        color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
        color = saturate(lerp(color, mat(EnvFresnelColor).xyz * mat(EnvFresnelColorBoost), fresnel));

        float cavityCurve = saturate(mask.x * 2.0);
        float edgeRough = saturate(
            saturate(smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                           (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                  mat(LayeredEdgeRoughMultiplier)) +
                     smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                           (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                  mat(LayeredEdgeRoughMultiplier1))) +
            smoothScaled(saturate(((2.0 - mask.y) - smoothCurve(cavityCurve) - mat(LayeredCavityRoughMin)) /
                                  (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                         mat(LayeredCavityRoughMultiplier)));
        float iceRough = saturate(lerp(mat(EnvRoughnessModifierInner), mat(EnvRoughnessModifierOutter), fresnel)) *
                         sampleMap(env::layer2RoughnessMap, uvIce).x;
        float layerRough = mat(LayeredRoughnessMultiplier) * lerp(sampleMap(env::layer1RoughnessMap, uv1).x, iceRough, ice);
        float metalValue = matOn(EnvUseMetalnessTexture) ? sampleMap(metal, uv1).x : mat(Metalness);

        Surface s;
        s.albedo = helltideDesaturate(saturate(color * mat(EnvAlbedoBrightness)));
        s.roughness = roughnessLerp(saturate(lerp(layerRough, saturate(layerRough + edgeRough), edgeRough)),
                                    mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetal(boostedMetal(saturate((mat(EnvMetalnessMaskLayer2) * (facing2 - 1.0) + 1.0) *
                                                             metalValue)));
        s.ao = mask.y;
        s.normal = tangentToView(normalize(float3(nxy, nz)), i);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
