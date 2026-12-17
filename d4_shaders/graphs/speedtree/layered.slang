// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree 8's opaque programs with a second layer beyond SpeedTreeOpaqueLayered's
// (graphs/speedtree/speedtree.slang), on the same sets (speedtree::LayeredUvs).

#include "prelude.slangh"
__include "graphs/speedtree/speedtree";

/// `speed_tree_8_opaque_pbr_layered`: a detail normal under the mapped one, which
/// overwrites it by EnvNormalBlendOverwriteStrength; the occlusion is its own map's
/// (the detail set).
public struct SpeedTreeOpaqueDetailLayered : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::LayeredUvs uv = speedtree::LayeredUvs(i);
        float3 b = unpackNormal(sampleMap(normal, uv.maps).xy);
        float3 d = unpackNormal(sampleMap(speedtree::detailNormalMap, uv.detail).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float3 tangent = normalize(float3((d.xy + b.xy) - strength * d.xy, strength * (b.z - d.z) + d.z));
        return speedtree::layeredOver(i, uv, tangent, sampleMap(roughness, uv.maps).xy, sampleMap(ao, uv.detail).x);
    }
};

/// `speed_tree_8_opaque_pbr`'s layered permutation that blends: the layer brings
/// its colour too, and a flat colour (EnvBlendColor) is laid where the mapped normal
/// faces EnvDir, which also scales the roughness. The normal is not bent.
public struct SpeedTreeOpaqueLayeredBlend : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::LayeredUvs uv = speedtree::LayeredUvs(i);
        float4 pigment = speedtree::pigmentAt(uv.pigment);
        float3 tangent = unpackNormal(sampleMap(normal, uv.maps).xy);
        float3 mapped = viewToWorld(tangentToView(tangent, i));
        float2 rough = sampleMap(roughness, uv.maps).xy;
        float4 layer = sampleMap(speedtree::layerMap, uv.layerMask);

        float3 color = speedtree::foliageDye(sampleMap(albedo, uv.maps).rgb, i, uv.dyeMask);
        float blend = env::facingMask(mat(LayeredDirectionalVector2).xyz, mapped, mat(LayeredDirectionalBias),
                                      mat(LayeredDirectionalPower)) *
                      mat(LayeredDirectionalOpacity) * layer.a;
        color = lerp(color, layer.rgb, blend);
        float envBlend = speedtree::envDirBlend(mapped) * mat(EnvBlendOpacity);
        color = lerp(color, mat(EnvBlendColor).xyz, envBlend);
        float3 layered = normalize(lerp(tangent, unpackNormal(sampleMap(speedtree::layerNormalMap, uv.layerNormal).xy), blend));
        color = speedtree::foliageGradient(uv.height) * lerp(pigment.rgb, color, speedtree::pigmentRamp(uv.height));
        float blendedRough = speedtree::envDirRoughness(rough.x, envBlend);

        return speedtree::foliage(speedtree::foliageHelltide(color),
                                  lerp(blendedRough, sampleMap(speedtree::layerRoughnessMap, uv.layerRoughness).x, blend),
                                  speedtree::foliageAo(rough), tangentToView(layered, i), 0.0,
                                  speedtree::clutterCoverageAt(i, pigment, uv.clutter), 1.0, 0.0, false);
    }
};
