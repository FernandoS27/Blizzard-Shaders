// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_blenddir_uvscale`: the directional blend on the world-dyed
// base, its maps raw (no brightness, roughness lerp or Helltide) and no glow;
// the dye's mask on BlendDirUvScaleUvs' TEXCOORD9.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvBlendDirUvScale : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);
        float3 n = unpackNormal(sampleMap(normal, uv01.xy).xy);
        env::BlendLayer layer = env::blendLayer(uv23.zw);
        float blend = env::blendDirWeight(n, layer.albedo.w, i);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord9().xy);

        Surface s;
        s.albedo = lerp(mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb, layer.albedo.rgb, blend);
        s.roughness = lerp(sampleMap(roughness, uv01.xy).x, layer.roughness, blend);
        s.metal = lerp(sampleMap(metal, uv01.xy).x, layer.metal, blend);
        s.ao = lerp(sampleMap(ao, env::occlusionUv(uv01.xy, uv23.xy, uv01.zw)).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
