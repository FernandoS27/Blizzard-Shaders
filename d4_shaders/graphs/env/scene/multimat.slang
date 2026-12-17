// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_multimat` (and its sub-normalized prop): no colour map; the
// albedo map's four channels lay five flat materials (colour, roughness,
// metalness) one over the other.

#include "prelude.slangh"

namespace diablo4::env
{
/// The five flat materials laid by @p masks's four channels: albedo, roughness and
/// metalness, the rest left unset.
Surface multiMatLayers(float4 masks)
{
    float r = lerp(mat(MultiMatRoughness00), mat(MultiMatRoughness01), masks.x);
    float k = lerp(mat(MultiMatMetallic00), mat(MultiMatMetallic01), masks.x);
    float3 c = lerp(mat(MultiMatAlbedo00).xyz, mat(MultiMatAlbedo01).xyz, masks.x);
    r = lerp(r, mat(MultiMatRoughness02), masks.y);
    k = lerp(k, mat(MultiMatMetallic02), masks.y);
    c = lerp(c, mat(MultiMatAlbedo02).xyz, masks.y);
    r = lerp(r, mat(MultiMatRoughness03), masks.z);
    k = lerp(k, mat(MultiMatMetallic03), masks.z);
    c = lerp(c, mat(MultiMatAlbedo03).xyz, masks.z);

    Surface s;
    s.albedo = lerp(c, mat(MultiMatAlbedo04).xyz, masks.w);
    s.roughness = lerp(r, mat(MultiMatRoughness04), masks.w);
    s.metal = lerp(k, mat(MultiMatMetallic04), masks.w);
    return s;
}
} // namespace diablo4::env

/// The multimat's sets: the masks and the occlusion on TEXCOORD7, the normal on 8.xy.
public struct MultiMatUvs
{
    public float2 masks, ao, normal;

    public __init(Interpolants i)
    {
        split(i.texcoord7(), masks, ao);
        normal = i.texcoord8().xy;
    }
};

public struct EnvSceneMultiMat : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        MultiMatUvs uv = MultiMatUvs(i);
        Surface s = env::multiMatLayers(sampleMap(albedo, uv.masks));
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
