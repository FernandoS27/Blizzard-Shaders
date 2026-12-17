// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_shadow`: the world-dyed surface darkened by a
// drifting shadow, read on polar UVs around the draw's bounds and pushed by a
// height map, and by a fresnel at the rim.

#include "prelude.slangh"

namespace diablo4::env
{
/// The shade's scrolls (its height map's, its own), shared with the layered shadow (layeredShade).
static const float kShadeHeightScroll = 0.04, kShadeScroll = 0.05;
/// The shade's contrast curve, its upper and lower halves; how fast grazing angles stop darkening.
static const float kShadeHighSlope = 1.1428571, kShadeHighBase = -0.14285707;
static const float kShadeLowBase = 2.3333333, kShadeLowSlope = 2.6666665, kShadeRimPower = 1.5;
} // namespace diablo4::env

public struct EnvSceneShadow : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 p = boundsUvw(ObjectLayout.objectPos(i).xyz);
        float a = toSigned(p.x);
        float2 top = float2(angleTurns(toSigned(p.y), a), 1.0 - p.z);
        float2 side = float2(angleTurns(toSigned(p.z), a), 1.0 - p.y);
        float time = scene::time();
        float m = saturate(sampleMap(env::shadowTopMap, top).x + sampleMap(env::shadowTopMap, float2(top.x + 0.5, top.y)).x);
        float h = sampleMap(env::shadowHeightMap, float2(top.x - time * env::kShadeHeightScroll, top.y)).x;
        float3 tanView = tangentView(-i.viewPosition(), i);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float k = (h - 0.5) * 0.5;
        float2 moved = float2((k * tanView.x) * invViewLen + top.x, (top.y - time * env::kShadeScroll) - (k * tanView.y) * invViewLen);
        float shade = sampleMap(env::shadowShadeMap, moved).x * m +
                      sampleMap(env::shadowShadeMap, float2(side.x, side.y - time * env::kShadeScroll)).x * (1.0 - m);
        float curve = shade >= 0.5 ? (toSigned(shade) / (shade * env::kShadeHighSlope + env::kShadeHighBase)) * 0.5 + 0.5
                                   : ((shade * 2.0) / (env::kShadeLowBase - shade * env::kShadeLowSlope)) * 0.5;
        float3 viewVec = normalize(normalize(-i.viewPosition()));
        float rim = powExp2(1.0 - abs(dot(viewVec, normalize(i.viewNormal()))), env::kShadeRimPower);

        env::Uvs at = PropLayoutAt8.uvs(i);
        float2 uv = at.standard();
        float4 base = sampleMap(albedo, at.albedo);
        float3 color = saturate(env::dyedAlbedo(base.rgb, at.dyeMask, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = ((1.0 - rim) * (1.0 - curve)) * color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, at.occlusion(uv)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
