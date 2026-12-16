// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `speed_tree_8_alpha_pbr`'s rain droplets (permutation 66): the blended alpha
// tree with drops beaded over its leaves. A droplet normal map (tex52) is
// tiled across the world's xy, each tile jittered and scattered by a noise
// (tex106), turned and slid down with time; where it is wet, the leaf faces
// up and a drop sits, the normal bends towards the sun and the leaf smooths.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::speedtree
{
/// 1 where @p x is above 0, else 0.
float stepAbove(float x) { return max(float(sign(x)), 0.0); }
} // namespace diablo4::speedtree

public struct SpeedTreeAlphaHydrophobic : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        speedtree::Surface t = speedtree::alpha(i, true);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, i.texcoord11().xy).xy), i);

        float3 world = worldPosition(i);
        float size = mat(EnvWetnessHydrophobicDropSize);
        float2 w = float2(size * world.y, size * world.x);
        float2 jitter = mad(sampleMap(tex106, w * 4.0).xy, 2.0, -1.0);
        float2 scatter = mad(sampleMap(tex106, w * 0.100000001).xy, 2.0, -1.0);
        float2 p = ((jitter * mat(EnvWetnessHydrophobicDropIrregularity) + w) +
                    scatter * mat(EnvWetnessHydrophobicDropScattering)) * 12.0 +
                   scene::time() * mat(EnvWetnessHydrophobicFallingSpeed);
        // Degrees to radians, a float above the nearest to pi/180.
        float angle = ((ceil(p.y) * 30.0 + scene::time() * mat(EnvWetnessHydrophobicRotationSpeed)) +
                       mat(EnvWetnessHydrophobicRotationScattering)) * 0.0174532942;
        float s = sin(angle), c = cos(angle);
        float2 cell = float2(fmod(p.x, 1.0), fmod(p.y, 1.0)) - 0.5;
        float2 dropUv = float2(dot(cell, float2(c, -s)), dot(cell, float2(s, c))) + 0.5;
        float3 drop = unpackNormal(sampleMap(tex52, dropUv).xy);
        float3 dropWorld = viewToWorld(tangentToView(drop, i));

        float3 bent = normalize(float3(dropWorld.z * mapped.xy + dropWorld.xy * mapped.z, dropWorld.z * mapped.z));
        float lit = exp2(log2(max(dot(mapped, viewToWorld(scene::sunDirection())), 0.100000001)));
        float3 bead = (-mapped - bent) + bent * 2.0 * lit;

        float amount = mat(EnvWetnessHydrophobicAmount);
        float tile = speedtree::stepAbove(fmod(abs(dropUv.y), amount) - (amount - 1.0)) *
                     speedtree::stepAbove(fmod(abs(dropUv.x), amount) - (amount - 1.0));
        float upright = speedtree::stepAbove(viewToWorld(i.viewNormal()).z -
                                    mat(EnvWetnessHydrophobicVerticalSlopeThreshold));
        float wet = speedtree::stepAbove(scene::wetness().y - mat(EnvWetnessHydrophobicWetnessThreshold));
        float rim = speedtree::stepAbove(0.100000001 - pow(drop.z, 70.0));
        float shiny = speedtree::stepAbove(0.100000001 - pow(drop.z, 25.0));

        float rough = t.surface.roughness;
        t.surface.roughness = (((upright * (0.200000003 - rough)) * wet) * tile) * shiny + rough;
        t.surface.normal = speedtree::foliageNormal(bead * 0.699999988 * rim * upright * wet * tile + mapped);
        return t;
    }
};
