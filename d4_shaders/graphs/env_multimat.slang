// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_multimat` (and its sub-normalized prop): no colour map; the
// albedo map's four channels lay five flat materials (colour, roughness,
// metalness) one over the other.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneMultiMat : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7();
        float4 m = sampleMap(albedo, uv01.xy);
        float r = lerp(mat(MultiMatRoughness00), mat(MultiMatRoughness01), m.x);
        float k = lerp(mat(MultiMatMetallic00), mat(MultiMatMetallic01), m.x);
        float3 c = lerp(mat(MultiMatAlbedo00).xyz, mat(MultiMatAlbedo01).xyz, m.x);
        r = lerp(r, mat(MultiMatRoughness02), m.y);
        k = lerp(k, mat(MultiMatMetallic02), m.y);
        c = lerp(c, mat(MultiMatAlbedo02).xyz, m.y);
        r = lerp(r, mat(MultiMatRoughness03), m.z);
        k = lerp(k, mat(MultiMatMetallic03), m.z);
        c = lerp(c, mat(MultiMatAlbedo03).xyz, m.z);

        Surface s;
        s.albedo = lerp(c, mat(MultiMatAlbedo04).xyz, m.w);
        s.roughness = lerp(r, mat(MultiMatRoughness04), m.w);
        s.metal = lerp(k, mat(MultiMatMetallic04), m.w);
        s.ao = sampleMap(ao, uv01.zw).x;
        s.normal = unpackNormal(sampleMap(normal, i.texcoord8().xy).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
