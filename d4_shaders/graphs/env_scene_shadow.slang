// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_shadow`: the world-dyed surface darkened by a
// drifting shadow, read on polar UVs around the draw's bounds and pushed by a
// height map, and by a fresnel at the rim.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneShadow : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 p = (i.texcoord7().xyz - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
        float a = p.x * 2.0 - 1.0;
        float2 top = float2(angleTurns(p.y * 2.0 - 1.0, a), 1.0 - p.z);
        float2 side = float2(angleTurns(p.z * 2.0 - 1.0, a), 1.0 - p.y);
        float time = scene::time();
        float m = saturate(sampleMap(tex89, top).x + sampleMap(tex89, float2(top.x + 0.5, top.y)).x);
        float h = sampleMap(tex99, float2(top.x - time * 0.0399999991, top.y)).x;
        float3 tanView = tangentView(-i.viewPosition(), i);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float k = (h - 0.5) * 0.5;
        float2 moved = float2((k * tanView.x) * invViewLen + top.x, (top.y - time * 0.0500000007) - (k * tanView.y) * invViewLen);
        float shade = sampleMap(tex97, moved).x * m +
                      sampleMap(tex97, float2(side.x, side.y - time * 0.0500000007)).x * (1.0 - m);
        float curve = shade >= 0.5 ? ((shade * 2.0 - 1.0) / (shade * 1.14285707 + -0.142857075)) * 0.5 + 0.5
                                   : ((shade * 2.0) / (2.33333325 - shade * 2.66666651)) * 0.5;
        float3 viewVec = normalize(normalize(-i.viewPosition()));
        float rim = powExp2(1.0 - abs(dot(viewVec, normalize(i.viewNormal()))), 1.5);

        float2 uv = mat(StandardTextureUVType) == UvSet.First ? i.texcoord8().xy : float2(0.0, 0.0);
        float4 base = sampleMap(albedo, i.texcoord8().xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord9().zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = ((1.0 - rim) * (1.0 - curve)) * color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, i.texcoord9().xy, i.texcoord8().zw)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
