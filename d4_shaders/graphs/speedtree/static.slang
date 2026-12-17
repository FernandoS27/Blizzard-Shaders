// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The last SpeedTree programs (P32), each the nearest built graph with what its
// permutation adds or drops; and the foliage under a static pigment
// (`scene_def_gbuff_tree_8_*_pbr`), its height measured up the appearance's bounds.

#include "prelude.slangh"
__include "graphs/speedtree/speedtree";

/// `scene_def_gbuff_tree_8_alpha_pbr`: `speed_tree_9_alpha_pbr`'s graph with a flat
/// pigment (StaticPigmentColor, its w the fade) for the map; with @p kBlended, the
/// EnvDir blend, unmasked (its permutation 0 has none).
public struct SpeedTree8AlphaStaticOf<let kBlended : bool> : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::StaticUvs uv = speedtree::StaticUvs(i);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv.maps).xy), i);
        float2 rough = sampleMap(roughness, uv.maps).xy;

        float4 base = sampleMap(albedo, uv.maps);
        float3 color = speedtree::foliageDye(base.rgb, i, uv.dyeMask);
        float roughnessValue = rough.x;
        if (kBlended)
        {
            float blend = speedtree::envDirBlend(viewToWorld(mapped)) * mat(EnvBlendOpacity);
            color = lerp(color, mat(EnvBlendColor).xyz, blend);
            roughnessValue = speedtree::envDirRoughness(rough.x, blend);
        }

        float t = saturate((saturate(mat(SpeedTreeColorGradHeightBias) + uv.height) - mat(PigmentGradientMin)) /
                           (mat(PigmentGradientMax) - mat(PigmentGradientMin)));
        float weight = saturate(smoothCurve(t) + mat(PigmentScalar)) *
                       (mat(PigmentScalar) < speedtree::kMinPigmentScalar ? 0.0 : 1.0);
        color = lerp(color, mat(StaticPigmentColor).xyz, weight);
        float3 gradient = speedtree::staticGradient(uv.height);

        float farAlpha = speedtree::foliageFarAlpha(i, base.a);

        return speedtree::foliage(speedtree::foliageHelltide(gradient * lerp(color, float3(weight, weight, weight), mat(DebugPigment))),
                                  roughnessValue, speedtree::foliageAo(rough), speedtree::foliageNormal(mapped), 0.0,
                                  speedtree::clutterCoverageAt(i, mat(StaticPigmentColor), uv.clutter),
                                  speedtree::thinnedFoliage(farAlpha),
                                  sampleMap(speedtree::translucencyMap, uv.maps).rgb * mat(TranslucencyScale), true);
    }
};
public typealias SpeedTree8AlphaStatic = SpeedTree8AlphaStaticOf<true>;
public typealias SpeedTree8AlphaStaticUnblended = SpeedTree8AlphaStaticOf<false>;

/// `scene_def_gbuff_tree_8_opaque_pbr`'s permutation 0: SpeedTreeOpaque with the flat
/// pigment and no world dye.
public struct SpeedTreeOpaqueStatic : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::StaticOpaqueUvs uv = speedtree::StaticOpaqueUvs(i);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv.maps).xy), i);
        float2 rough = sampleMap(roughness, uv.maps).xy;

        return speedtree::foliage(speedtree::foliageHelltide(speedtree::staticPigment(sampleMap(albedo, uv.maps).rgb, uv.height)),
                                  rough.x, speedtree::foliageAo(rough), speedtree::foliageNormal(mapped), 0.0,
                                  speedtree::clutterCoverageAt(i, mat(StaticPigmentColor), uv.clutter), 1.0,
                                  mat(TranslucencyTint).xyz * sampleMap(speedtree::translucencyMap, uv.translucency).rgb *
                                      mat(TranslucencyScale),
                                  matOn(EnvUseTranslucency));
    }
};

/// Its permutation 2: the EnvDir blend (SpeedTreeOpaqueBlend's, undyed) under the flat
/// pigment.
public struct SpeedTreeOpaqueStaticBlend : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::StaticUvs uv = speedtree::StaticUvs(i);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv.maps).xy), i);
        float2 rough = sampleMap(roughness, uv.maps).xy;

        float blend = speedtree::envDirBlend(viewToWorld(mapped)) * mat(EnvBlendOpacity);
        float3 color = lerp(sampleMap(albedo, uv.maps).rgb, mat(EnvBlendColor).xyz, blend);

        return speedtree::foliage(speedtree::foliageHelltide(speedtree::staticPigment(color, uv.height)),
                                  speedtree::envDirRoughness(rough.x, blend), speedtree::foliageAo(rough),
                                  speedtree::foliageNormal(mapped), 0.0,
                                  speedtree::clutterCoverageAt(i, mat(StaticPigmentColor), uv.clutter), 1.0, 0.0, false);
    }
};

/// `speed_tree_9_opaque_pbr_nearMask`: SpeedTreeOpaque, its clutter cut times the
/// near mask and the dither (the clutter fade) both cut and tested.
public struct SpeedTreeOpaqueNearMask : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::Surface t = SpeedTreeOpaque.evaluate(i);
        float near = env::nearMask(i, ditherNoise(i.position().xy));
        float kept = (speedtree::OpaqueUvs(i).clutter >= ditherThreshold(i.position().xy) ? 1.0 : 0.0) * near *
                     t.surface.coverage;
        t.surface.coverage = kept;
        t.surface.alpha = kept;
        return t;
    }
};

/// `speed_tree_8_alpha_pbr_Standard_DoubleSided_EmissiveTranslucency`: the blended
/// alpha tree (speedtree::alpha's) with speed_tree_9's alpha and no translucency map;
/// it glows where its normal turns from the sun.
public struct SpeedTree8AlphaEmissiveTranslucency : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::AlphaUvs uv = speedtree::AlphaUvs(i);
        float4 pigment = speedtree::pigmentAt(uv.pigment);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv.maps).xy), i);
        float2 rough = sampleMap(roughness, uv.maps).xy;

        float4 base = sampleMap(albedo, uv.maps);
        float blend = mat(EnvBlendOpacity) * sampleMap(worldDyeMask, uv.dyeMask).x * speedtree::envDirBlend(viewToWorld(mapped));
        float3 color = lerp(speedtree::foliageDye(base.rgb, i, uv.dyeMask), mat(EnvBlendColor).xyz, blend);
        float weight = speedtree::pigmentWeight(uv.height);
        color = lerp(color, pigment.rgb, weight);
        color = speedtree::foliageGradient(uv.height) * lerp(color, float3(weight, weight, weight), mat(DebugPigment));

        float farAlpha = speedtree::foliageFarAlpha(i, base.a);
        float3 n = speedtree::foliageNormal(mapped);
        float away = 1.0 - max(dot(n, scene::sunDirection()), 0.0);

        return speedtree::foliage(speedtree::foliageHelltide(color), speedtree::envDirRoughness(rough.x, blend),
                                  speedtree::foliageAo(rough), n,
                                  pow(away, mat(TranslucencyEmissiveScatter)) * mat(TranslucencyEmissiveIntensity) * scene::sunStrength(),
                                  speedtree::clutterCoverageAt(i, pigment, uv.clutter), speedtree::thinnedFoliage(farAlpha), 0.0, false);
    }
};
