// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_chest_resplendent`: the metal goes gold and takes a sphere-mapped
// reflection scrolling with time, which glitters (against the blue noise) in
// the emission as far as the actor lets it.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropChestResplendent : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv23 = i.texcoord8(), uv45 = i.texcoord9();
        float3 n = unpackNormal(sampleMap(normal, uv45.xy).xy);
        float3 r = reflect(normalize(-normalize(-i.viewPosition())), normalize(tangentToView(n, i)));
        float k = 0.5 / sqrt((r.x * r.x + r.y * r.y) + (r.z + 1.0) * (r.z + 1.0));
        float2 sphere = float2(r.x * k + 0.5, 0.5 - r.y * k);
        float4 reflection = sampleMap(tex13, float2(sphere.x - scene::time() * 0.25, sphere.y));
        float metal = sampleMap(metal, uv23.xy).x;
        float shine = reflection.w * sampleMap(worldDyeMask, float2(sphere.x, sphere.y - scene::time() * 0.125)).x * metal;
        float rough = sampleMap(roughness, uv45.zw).x;
        float glitter = shine * gActor[58].x * mat(Emissive) * rough * ditherNoise(i.position().xy);
        float3 gold = lerp(sampleMap(albedo, uv23.zw).rgb, float3(0.113921002, 0.0677250028, 0.0160680003), metal);

        Surface s;
        s.albedo = lerp(gold, reflection.rgb, shine);
        s.roughness = rough;
        s.metal = metal;
        s.ao = 1.0;
        s.normal = n;
        s.emission = glitter * (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
