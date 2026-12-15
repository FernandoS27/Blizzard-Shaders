// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_shadow`: the world-dyed surface darkened by a
// drifting shadow, read on polar UVs around the draw's bounds and pushed by a
// height map, and by a fresnel at the rim.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneShadow : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 p = (i.texcoord7().xyz - d4BoundsMin().xyz) / (d4BoundsMax().xyz - d4BoundsMin().xyz);
        float a = p.x * 2.0 - 1.0;
        float2 top = float2(atan2(p.y * 2.0 - 1.0, a) * 0.159154937 + 0.5, 1.0 - p.z);
        float2 side = float2(atan2(p.z * 2.0 - 1.0, a) * 0.159154937 + 0.5, 1.0 - p.y);
        float t = d4Time();
        float m = saturate(d4Sample(tex89, top).x + d4Sample(tex89, float2(top.x + 0.5, top.y)).x);
        float h = d4Sample(tex99, float2(top.x - t * 0.0399999991, top.y)).x;
        float3 tv = d4TangentView(-i.viewPosition(), i);
        float r = rsqrt(dot(tv, tv));
        float k = (h - 0.5) * 0.5;
        float2 moved = float2((k * tv.x) * r + top.x, (top.y - t * 0.0500000007) - (k * tv.y) * r);
        float shade = d4Sample(tex97, moved).x * m +
                      d4Sample(tex97, float2(side.x, side.y - t * 0.0500000007)).x * (1.0 - m);
        float curve = shade >= 0.5 ? ((shade * 2.0 - 1.0) / (shade * 1.14285707 + -0.142857075)) * 0.5 + 0.5
                                   : ((shade * 2.0) / (2.33333325 - shade * 2.66666651)) * 0.5;
        float3 v = normalize(normalize(-i.viewPosition()));
        float rim = exp2(log2(1.0 - abs(dot(v, normalize(i.viewNormal())))) * 1.5);

        float2 uv = mat(StandardTextureUVType) == 0.0 ? i.texcoord8().xy : float2(0.0, 0.0);
        float4 base = d4Sample(albedo, i.texcoord8().xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord9().zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());

        float threshold = d4DitherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);

        D4Surface s;
        s.albedo = ((1.0 - rim) * (1.0 - curve)) * color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, i.texcoord9().xy, i.texcoord8().zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
