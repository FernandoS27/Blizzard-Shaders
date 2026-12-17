// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_blenddir_uvscale`: the directional blend on the world-dyed
// base, its maps raw (no brightness, roughness lerp or Helltide) and no glow;
// the dye's mask on BlendDirUvScaleUvs' TEXCOORD9.

#include "prelude.slangh"
__include "graphs/env/blend_dir/blend_dir";

public struct EnvBlendDirUvScale : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BlendDirLayout uv = BlendDirLayout.at7(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 n = unpackNormal(sampleMap(normal, uv.maps.albedo).xy);
        env::BlendLayer layer = env::blendLayer(uv.layer);
        float blend = env::blendDirWeight(n, layer.albedo.w, i);
        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);

        Surface s;
        s.albedo = lerp(color, layer.albedo.rgb, blend);
        s.roughness = lerp(sampleMap(roughness, uv.maps.albedo).x, layer.roughness, blend);
        s.metal = lerp(sampleMap(metal, uv.maps.albedo).x, layer.metal, blend);
        s.ao = lerp(sampleMap(ao, uv.maps.occlusion(uv.maps.albedo)).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
