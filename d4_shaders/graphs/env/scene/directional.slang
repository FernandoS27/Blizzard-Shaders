// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_directional_blend`: the scene's world-dyed surface
// (no HSV shift, no glow), its colour lerped toward layered_directional_color
// where the mapped normal faces the directional vector.

#include "prelude.slangh"
__include "graphs/env/prop/va_sub";

public struct EnvSceneDirectionalBlend : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = VaSubLayout.uvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 n = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        float w = env::directionalAmount(viewToWorld(tangentToView(n, i)));
        color = saturate(lerp(color, mat(LayeredDirectionalColor).xyz, w) * mat(EnvAlbedoBrightness));

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = n;
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
