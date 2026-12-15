// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_blenddir_uvscale`: the directional blend on the world-dyed
// base, its maps raw (no brightness, roughness lerp or Helltide) and no glow;
// the dye's mask on BlendDirUvScaleUvs' TEXCOORD9.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvBlendDirUvScale : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.xy);
        float3 n = d4UnpackNormal(d4Sample(normal, uv01.xy).xy);
        D4BlendLayer layer = d4BlendLayer(uv23.zw);
        float blend = d4BlendDirWeight(n, layer.albedo.w, i);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord9().xy);

        D4Surface s;
        s.albedo = lerp(mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb, layer.albedo.rgb, blend);
        s.roughness = lerp(d4Sample(roughness, uv01.xy).x, layer.roughness, blend);
        s.metal = lerp(d4Sample(metal, uv01.xy).x, layer.metal, blend);
        s.ao = lerp(d4Sample(ao, d4AoUv(uv01.xy, uv23.xy, uv01.zw)).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
