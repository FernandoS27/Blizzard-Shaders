// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `speed_tree_8_alpha_pbr`'s rain droplets (permutation 66): the blended alpha
// tree with drops beaded over its leaves. A droplet normal map is tiled across
// the world's xy, each tile jittered and scattered by a noise, turned and slid
// down with time; where it is wet, the leaf faces up and a drop sits, the normal
// bends towards the sun and the leaf smooths.

#include "prelude.slangh"
__include "graphs/speedtree/speedtree";

namespace diablo4::speedtree
{
/// The drops' tiling: the jitter's noise at 4 times the drop size and the scatter's at
/// a tenth, 12 tiles a unit; each row of tiles turned 30 degrees more.
static const float kJitterScale = 4.0;
static const float kScatterScale = 0.1;
static const float kDropTiles = 12.0;
static const float kRowTurn = 30.0;
/// The sun's light on a bead never drops below this.
static const float kMinBeadLight = 0.1;
/// A drop's rim and its shine: where its normal's z raised to these stays under 0.1.
static const float kDropEdge = 0.1;
static const float kRimPower = 70.0;
static const float kShinePower = 25.0;
/// A wet leaf's roughness, and how far the bead bends its normal.
static const float kWetRoughness = 0.2;
static const float kBeadBend = 0.7;

/// 1 where @p x is above 0, else 0.
float stepAbove(float x) { return max(float(sign(x)), 0.0); }
} // namespace diablo4::speedtree

public struct SpeedTreeAlphaHydrophobic : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::Surface t = speedtree::alpha(i, true);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, speedtree::AlphaUvs(i).maps).xy), i);

        float3 world = worldPosition(i);
        float size = mat(EnvWetnessHydrophobicDropSize);
        float2 w = float2(size * world.y, size * world.x);
        float2 jitter = mad(sampleMap(speedtree::dropNoiseMap, w * speedtree::kJitterScale).xy, 2.0, -1.0);
        float2 scatter = mad(sampleMap(speedtree::dropNoiseMap, w * speedtree::kScatterScale).xy, 2.0, -1.0);
        float2 p = ((jitter * mat(EnvWetnessHydrophobicDropIrregularity) + w) +
                    scatter * mat(EnvWetnessHydrophobicDropScattering)) * speedtree::kDropTiles +
                   scene::time() * mat(EnvWetnessHydrophobicFallingSpeed);
        float angle = ((ceil(p.y) * speedtree::kRowTurn + scene::time() * mat(EnvWetnessHydrophobicRotationSpeed)) +
                       mat(EnvWetnessHydrophobicRotationScattering)) * kDegreesToRadians;
        float s = sin(angle), c = cos(angle);
        float2 cell = float2(fmod(p.x, 1.0), fmod(p.y, 1.0)) - 0.5;
        float2 dropUv = float2(dot(cell, float2(c, -s)), dot(cell, float2(s, c))) + 0.5;
        float3 drop = unpackNormal(sampleMap(speedtree::dropNormalMap, dropUv).xy);
        float3 dropWorld = viewToWorld(tangentToView(drop, i));

        float3 bent = normalize(float3(dropWorld.z * mapped.xy + dropWorld.xy * mapped.z, dropWorld.z * mapped.z));
        float lit = exp2(log2(max(dot(mapped, viewToWorld(scene::sunDirection())), speedtree::kMinBeadLight)));
        float3 bead = (-mapped - bent) + bent * 2.0 * lit;

        float amount = mat(EnvWetnessHydrophobicAmount);
        float tile = speedtree::stepAbove(fmod(abs(dropUv.y), amount) - (amount - 1.0)) *
                     speedtree::stepAbove(fmod(abs(dropUv.x), amount) - (amount - 1.0));
        float upright = speedtree::stepAbove(viewToWorld(i.viewNormal()).z -
                                    mat(EnvWetnessHydrophobicVerticalSlopeThreshold));
        float wet = speedtree::stepAbove(scene::wetness() - mat(EnvWetnessHydrophobicWetnessThreshold));
        float rim = speedtree::stepAbove(speedtree::kDropEdge - pow(drop.z, speedtree::kRimPower));
        float shiny = speedtree::stepAbove(speedtree::kDropEdge - pow(drop.z, speedtree::kShinePower));

        float rough = t.surface.roughness;
        t.surface.roughness = (((upright * (speedtree::kWetRoughness - rough)) * wet) * tile) * shiny + rough;
        t.surface.normal = speedtree::foliageNormal(bead * speedtree::kBeadBend * rim * upright * wet * tile + mapped);
        return t;
    }
};
