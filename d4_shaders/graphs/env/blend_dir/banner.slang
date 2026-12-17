// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex-animated directional blends (`*_blenddir_vertanim_banner_*`,
// `*_blenddir_vertAnim_buoyancy`): EnvBlendDir's layer over the world-dyed
// colour, no HSV shift, its sets moved up by the animation's.

#include "prelude.slangh"
__include "graphs/env/blend_dir/blend_dir";

/// Where a blend's maps sit.
public interface IBlendDirSets
{
    static BlendDirLayout uvs(Interpolants i);
}

/// The banner's.
public struct BlendDirSetsBanner : IBlendDirSets
{
    public static BlendDirLayout uvs(Interpolants i) { return BlendDirLayout.banner(i); }
}

/// The buoyant scenes'.
public struct BlendDirSetsBuoyancy : IBlendDirSets
{
    public static BlendDirLayout uvs(Interpolants i) { return BlendDirLayout.at8(i); }
}

public struct EnvBlendDirNoHsv<S : IBlendDirSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BlendDirLayout uv = S.uvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 n = unpackNormal(sampleMap(normal, uv.maps.albedo).xy);
        env::BlendLayer layer = env::blendLayer(uv.layer);
        float blend = env::blendDirWeight(n, layer.albedo.w, i);

        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        color = saturate(lerp(color, layer.albedo.rgb, blend) * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv.maps.albedo).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv.maps.albedo).x, layer.metal, blend));
        s.ao = lerp(sampleMap(ao, uv.maps.occlusion(uv.maps.albedo)).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }
};

/// The props' blue-noise blends (`prop_def_gbuff_blenddir_bluenoise_alphatest*`).
public struct BlendDirSetsProp : IBlendDirSets
{
    public static BlendDirLayout uvs(Interpolants i) { return BlendDirLayout.at7(i); }
}

/// The same, its alpha worn away by the blue noise before the pass's test.
public struct EnvBlendDirBlueNoise<S : IBlendDirSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvBlendDirNoHsv<S>.evaluate(i);
        s.alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + s.alpha);
        return s;
    }
};
