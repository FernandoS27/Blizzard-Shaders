// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The swinging props and banners (`*_def_gbuff_basic_vertanim_pivotswing_*`):
// the banner's world-dyed surface without its HSV shift or alpha map, an
// emissive colour no map drives, and light passing through the cloth.

#include "prelude.slangh"
__include "graphs/env/banner/banner";

/// The pivots' sets: env::subUvs on TEXCOORD8-11.
public struct PivotSwingLayout
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        return env::subUvs(i.texcoord8(), i.texcoord9(), i.texcoord10(), i.texcoord11());
    }
};

public struct EnvPivotSwing : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = PivotSwingLayout.uvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float glow = 0.0;
        float3 color = saturate(env::bannerColor(base, glow, uv.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = mat(AlphaScalar) * base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Uvs maps = PivotSwingLayout.uvs(i).maps;
        return env::bannerTranslucency(i, maps.albedo, maps.dyeMask);
    }
};
