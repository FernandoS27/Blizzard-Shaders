// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_triplanar`: albedo, normal and roughness projected on the
// world's three planes, as EnvTriplanarShrink without the flat colour or the
// shrink.

#include "prelude.slangh"

namespace diablo4::env
{
/// The XY plane's normal is turned a hair (the game's folded constants).
static const float kTopTurn = asfloat(0x3672EEF5u);
static const float kTopTurnScale = asfloat(0x36F2EEF5u);

/// The triplanar normal in world space, scaled by EnvNormalIntensity: the YZ and XZ
/// planes set in a frame about world up as EnvLayered1Bidirectional's, the XY plane's
/// (its axes swapped) over them where @p n faces up.
[ForceInline]
float3 triplanarNormal(float3 p, float3 n, float power, float towardsX)
{
    float3 nA = unpackNormal(sampleMap(normal, p.yz).xy);
    float3 nB = unpackNormal(sampleMap(normal, p.xz).xy);
    float bx = nB.x * (dot(n, float3(0.0, 1.0, 0.0)) >= 0.0 ? -1.0 : 1.0);
    float3 proj = float3(lerp(bx, nA.x * (dot(n, float3(1.0, 0.0, 0.0)) >= 0.0 ? 1.0 : -1.0), towardsX),
                         towardsX * (nB.y - nA.y) - nB.y, lerp(nB.z, nA.z, towardsX));
    bool upright = alongUp(n);
    float3 bitangent = upright ? float3(0.0, 1.0, 0.0) : normalize(float3(n.x * n.z, n.z * n.y, n.x * -n.x - n.y * n.y));
    float2 tangent = upright ? float2(1.0, 0.0) : normalize(float3(n.y, -n.x, 0.0)).xy;
    float3 world = float3(bitangent.xy * proj.y + proj.z * n.xy + tangent * proj.x,
                          bitangent.z * proj.y + proj.z * n.z);

    float2 t = sampleMap(normal, p.yx).xy;
    float3 nC = unpackNormal(t);
    float3 top = float3((kTopTurn - t.x * kTopTurnScale) - nC.y, (kTopTurn - t.y * kTopTurnScale) + nC.x, nC.z);
    float3 blended = lerp(world, top, saturate(pow(abs(n.z), power)));
    return normalize(float3(blended.xy * mat(EnvNormalIntensity), blended.z));
}

/// The roughness map's three planes, blended by how much @p n faces each.
float triplanarRoughness(float3 p, float3 n, float power)
{
    return lerp(lerp(sampleMap(roughness, p.yz).x, sampleMap(roughness, p.xz).x,
                     pow(abs(dot(n, float3(0.0, 1.0, 0.0))), power)),
                sampleMap(roughness, p.yx).x, pow(abs(dot(n, float3(0.0, 0.0, 1.0))), power));
}

/// EnvTriplanar's surface, whole: the soft forms take it without the dither's coverage, whose
/// blue noise their programs do not read.
Surface triplanarSurface(Interpolants i)
{
    float3 p = mat(EnvWorldProjectionTiling) * worldPosition(i);
    float3 n = viewToWorld(i.viewNormal());
    float power = mat(EnvWorldProjectionMaskPower);
    float towardsX = saturate(pow(abs(n.x), power));

    float3 projected = lerp(lerp(sampleMap(albedo, p.yz).xyz, sampleMap(albedo, p.xz).xyz,
                              pow(abs(dot(n, float3(0.0, 1.0, 0.0))), power)),
                         sampleMap(albedo, p.yx).xyz, pow(abs(dot(n, float3(0.0, 0.0, 1.0))), power));

    float3 nn = env::triplanarNormal(p, n, power, towardsX);
    float rough = env::triplanarRoughness(p, n, power);
    float3 color = saturate(saturate(projected) * mat(EnvAlbedoBrightness));

    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
    s.metal = gbuffer::encodeMetal(0.0);
    s.ao = 1.0;
    s.normal = mul((float3x3)scene::view(), nn);
    s.emission = 0.0;
    s.coverage = 1.0;
    s.alpha = 1.0;
    return s;
}
} // namespace diablo4::env

public struct EnvTriplanar : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::triplanarSurface(i);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        return s;
    }
};
