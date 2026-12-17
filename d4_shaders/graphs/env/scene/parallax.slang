// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_parallax`: the world-dyed surface on a UV shifted once along
// the view by a height map (tex10), its sets each map's own off the standard
// UV type; no dither, no glow.

#include "prelude.slangh"
__include "graphs/env/prop/va_sub";

public struct EnvSceneParallax : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs at = VaSubLayout.uvs(i);
        float3 tanView = tangentView(-i.viewPosition(), i);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float2 unshifted = at.maps.albedo;
        float h = (sampleMap(env::bumpMap, unshifted).x - mat(BumpOffsetReferencePlane)) * mat(BumpOffsetHeightRatio);
        float2 uv = float2(h * tanView.x * invViewLen + unshifted.x, unshifted.y - h * tanView.y * invViewLen);
        float4 base = sampleMap(albedo, uv);
        float3 color = saturate(env::dyedAlbedo(base.rgb, at.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        bool std = mat(StandardTextureUVType) == UvSet.First;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, std ? uv : at.roughness).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, std ? uv : at.metal).x);
        s.ao = sampleMap(ao, at.maps.occlusion(std ? uv : at.ao)).x;
        s.normal = unpackNormal(sampleMap(normal, std ? uv : at.normal).xy);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
