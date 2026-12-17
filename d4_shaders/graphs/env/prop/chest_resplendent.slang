// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_chest_resplendent`: the metal goes gold and takes a sphere-mapped
// reflection scrolling with time, which glitters (against the blue noise) in
// the emission as far as the actor lets it.

#include "prelude.slangh"

/// The chest's maps: metal and albedo, normal and roughness.
struct ChestUvs
{
    float2 metal, albedo, normal, roughness;

    __init(Interpolants i)
    {
        split(i.texcoord8(), metal, albedo);
        split(i.texcoord9(), normal, roughness);
    }
}

public struct EnvPropChestResplendent : IGraph
{
    /// How fast the reflection's u and its shine's v scroll.
    static const float kReflectionScroll = 0.25;
    static const float kShineScroll = 0.125;
    /// The gold the metal goes.
    static const float3 kGold = float3(0.113921, 0.067725, 0.016068);

    public static Surface evaluate(Interpolants i)
    {
        ChestUvs uv = ChestUvs(i);
        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 r = reflect(normalize(-normalize(-i.viewPosition())), normalize(tangentToView(n, i)));
        float k = 0.5 / sqrt((r.x * r.x + r.y * r.y) + (r.z + 1.0) * (r.z + 1.0));
        float2 sphere = float2(r.x * k + 0.5, 0.5 - r.y * k);
        float4 reflection = sampleMap(env::sphereReflectionMap, float2(sphere.x - scene::time() * kReflectionScroll, sphere.y));
        float metal = sampleMap(metal, uv.metal).x;
        float shine = reflection.w * sampleMap(worldDyeMask, float2(sphere.x, sphere.y - scene::time() * kShineScroll)).x * metal;
        float rough = sampleMap(roughness, uv.roughness).x;
        float glitter = shine * actor::chestGlitter() * mat(Emissive) * rough * ditherNoise(i.position().xy);
        float3 gold = lerp(sampleMap(albedo, uv.albedo).rgb, kGold, metal);

        Surface s;
        s.albedo = lerp(gold, reflection.rgb, shine);
        s.roughness = rough;
        s.metal = metal;
        s.ao = 1.0;
        s.normal = n;
        s.emission = glitter * inverseExposure();
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
