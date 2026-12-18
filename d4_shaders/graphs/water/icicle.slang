// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gwatr_icicle` (V5 round 4, layer 18): the layered directional blend's first layer
// (nodes/env/layered.slang) where the base faces layer 2's direction, and elsewhere ice: two
// colour layers, one parallaxed, half over the scene behind bent by the ice's normal.

#include "prelude.slangh"

/// Where the icicle reads its maps: the mask and base (TEXCOORD7.xy), the ice's normal (8.xy)
/// and its layers (8.zw).
public struct WaterIcicleUvs
{
    public float2 mask, ice, layers;

    public __init(Interpolants i)
    {
        mask = i.texcoord7().xy;
        ice = i.texcoord8().xy;
        layers = i.texcoord8().zw;
    }
};

namespace diablo4::water
{
/// The ice's normal, its first colour layer's mask over the background, and its second colour
/// layer, read deeper along the view [inferred: tex48, tex13, tex10].
public property Texture2D<float4> icicleNormalMap { get { return tex48; } }
public property Texture2D<float4> icicleLayerMap { get { return tex13; } }
public property Texture2D<float4> icicleDeepMap { get { return tex10; } }

/// How deep the second layer lies along the tangent-space view.
static const float kIcicleDepth = 0.1;
/// How far the ice's normal bends the scene behind: its texel's xy to -10..10, its z's lean 10.
static const float kIcicleLean = 10.0;
/// The ice's roughness.
static const float kIcicleRoughness = 0.05;
/// RT2.y holds the ice's share in its low five bits: 0..1 to 15.5..31 levels.
static const float kIcicleShareBits = 15.5;

/// The ice's colour: the background toward the first layer by its mask, plus the second
/// layer read kIcicleDepth deeper along the view, saturated.
float3 icicleColor(WaterIcicleUvs uv, Interpolants i)
{
    float3 view = tangentView(-i.viewPosition(), i);
    float invLen = rsqrt(dot(view, view));
    float2 deepUv = float2(uv.layers.x - (view.x * kIcicleDepth) * invLen, (view.y * kIcicleDepth) * invLen + uv.layers.y);
    float3 background = mat(EnvIceColorBG).xyz;
    return saturate((background + sampleMap(icicleDeepMap, deepUv).x * mat(EnvIceColorLayer2).xyz) +
                    (mat(EnvIceColorLayer1).xyz - background) * sampleMap(icicleLayerMap, uv.layers).x);
}
} // namespace diablo4::water

/// `scene_def_gwatr_icicle`: dithered by the draw's fade, its soft edge tested and blended by.
public struct WaterIcicle : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        WaterIcicleUvs uv = WaterIcicleUvs(i);
        float4 mask = sampleMap(env::layeredMaskMap, uv.mask);
        float3 baseNormal = unpackNormal(sampleMap(normal, env::paintstrokeUv(uv.mask, mask.x)).xy);
        float2 uv1 = float2(mat(Layer1UScale) * uv.mask.x, mat(Layer1VScale) * uv.mask.y) * mat(LayeredTiling1);
        float4 albedo1 = sampleMap(env::layer1AlbedoMap, uv1);

        // The ice shows where layer 2's blend does not: away from its direction, under its height.
        float facing2 = env::layer2Facing(viewToWorld(tangentToView(baseNormal, i)));
        float ice = 1.0 - env::layer2Blend(facing2, albedo1.w * mat(LayeredDirectionalHeightIntensity2));

        // Half the ice's colour over the scene behind, bent by its normal.
        float4 iceTexel = sampleMap(water::icicleNormalMap, uv.ice);
        float3 iceNormal = unpackNormal(iceTexel.xy);
        float3 lean = float3(iceTexel.x * (water::kIcicleLean * 2.0) - water::kIcicleLean,
                             iceTexel.y * (water::kIcicleLean * 2.0) - water::kIcicleLean,
                             (iceNormal.z - 1.0) * water::kIcicleLean + 1.0);
        float3 behind = water::refracted(water::refractedUv(water::screenUv(i), tangentToView(lean, i), i.viewPosition().z));
        float3 iceColor = water::icicleColor(uv, i);
        float3 color = ((iceColor - albedo1.rgb) + (behind - iceColor) * 0.5) * ice + albedo1.rgb;

        // Layer 1's normal toward the ice's, laid over the base by the overwrite strength.
        float3 n1 = unpackNormal(sampleMap(env::layer1NormalMap, uv1).xy);
        float strength = mat(EnvNormalBlendOverwriteStrength);
        float2 nxy = (n1.xy + baseNormal.xy) + ice * (iceNormal.xy - n1.xy) - strength * baseNormal.xy;
        float nz = ((n1.z - baseNormal.z) + ice * (iceNormal.z - n1.z)) * strength + baseNormal.z;

        // The edge and cavity tints and roughness, as the one-layer blend's.
        float edge = smoothScaled(
            saturate((mask.x - mat(LayeredEdgeColorMin)) / (mat(LayeredEdgeColorMax) - mat(LayeredEdgeColorMin))),
            mat(LayeredEdgeColorOpacity));
        float cavity = smoothScaled(saturate(((1.0 - mask.x) - mat(LayeredCavityColorMin)) /
                                             (mat(LayeredCavityColorMax) - mat(LayeredCavityColorMin))),
                                    mat(LayeredCavityColorOpacity));
        color = lerp(color, mat(LayeredEdgeColor).xyz, edge);
        color = lerp(color, mat(LayeredCavityColor).xyz, cavity);
        float cavityCurve = saturate(mask.x * 2.0);
        float edgeRough = saturate(
            smoothScaled(saturate(((2.0 - mask.y) - smoothCurve(cavityCurve) - mat(LayeredCavityRoughMin)) /
                                  (mat(LayeredCavityRoughMax) - mat(LayeredCavityRoughMin))),
                         mat(LayeredCavityRoughMultiplier)) +
            saturate(smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin)) /
                                           (mat(LayeredEdgeRoughMax) - mat(LayeredEdgeRoughMin))),
                                  mat(LayeredEdgeRoughMultiplier)) +
                     smoothScaled(saturate((mask.x - mat(LayeredEdgeRoughMin1)) /
                                           (mat(LayeredEdgeRoughMax1) - mat(LayeredEdgeRoughMin1))),
                                  mat(LayeredEdgeRoughMultiplier1))));
        float layerRough = mat(LayeredRoughnessMultiplier) *
                           lerp(sampleMap(env::layer1RoughnessMap, uv1).x, water::kIcicleRoughness, ice);
        float rough = lerp(layerRough, saturate(layerRough + edgeRough), edgeRough);

        Surface s;
        s.albedo = helltideDesaturate(saturate(mat(EnvAlbedoBrightness) * saturate(color)));
        s.roughness = roughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
        s.metal = round(ice * water::kIcicleShareBits + water::kIcicleShareBits) * kByteStep;
        s.ao = mask.y;
        s.normal = tangentToView(normalize(normalize(float3(nxy, nz))), i);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = env::softEdge(i);
        return s;
    }
};
