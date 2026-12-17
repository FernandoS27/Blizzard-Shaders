// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A cinematic's two-sided prop (`IGC_prop_def_gbuff_basic_doublesided_BLACtest`):
// the world-dyed prop lerped towards a second colour map, its alpha eaten by a
// dissolve map, a constant occlusion.

#include "prelude.slangh"

/// The test's sets: the albedo and the second map on TEXCOORD7, the dye's mask and the
/// emissive on 8, the dissolve on 9.xy.
public struct BlacTestUvs
{
    public env::Uvs maps;
    public float2 second, dissolve;

    public __init(Interpolants i)
    {
        split(i.texcoord7(), maps.albedo, second);
        split(i.texcoord8(), maps.dyeMask, maps.emissive);
        dissolve = i.texcoord9().xy;
    }
};

/// IGCColorLerp both mixes the dyed colour over the second map and stands for the
/// occlusion; AlphaDissolve mixes in the dissolve map's bite.
public struct EnvIgcPropBlacTest : IGraph
{
    static const float kBiteOffset = -0.15;

    public static Surface evaluate(Interpolants i)
    {
        BlacTestUvs at = BlacTestUvs(i);
        float4 base = sampleMap(albedo, at.maps.albedo);
        float3 color = saturate(env::dyedAlbedo(base.rgb, at.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        float2 uv = at.maps.standard();
        float threshold = ditherThreshold(i.position().xy);
        float bite = (sampleMap(env::blacDissolveMap, at.dissolve).x + kBiteOffset) * base.a;

        Surface s;
        s.albedo = lerp(sampleMap(env::blacSecondMap, at.second).rgb, color, mat(IGCColorLerp));
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = mat(IGCColorLerp);
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = env::propGlow(at.maps.emissive, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = lerp(base.a, bite, mat(AlphaDissolve));
        return s;
    }
};
