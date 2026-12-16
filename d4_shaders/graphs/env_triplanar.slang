// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_triplanar`: albedo, normal and roughness projected on the
// world's three planes, as EnvTriplanarShrink without the flat colour or the
// shrink.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvTriplanar : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 p = mat(EnvWorldProjectionTiling) * worldPosition(i);
        float3 n = viewToWorld(i.viewNormal());
        float power = mat(EnvWorldProjectionMaskPower);
        float towardsX = saturate(pow(abs(n.x), power));

        float3 albedo = lerp(lerp(sampleMap(albedo, p.yz).xyz, sampleMap(albedo, p.xz).xyz,
                                  pow(abs(dot(n, float3(0.0, 1.0, 0.0))), power)),
                             sampleMap(albedo, p.yx).xyz, pow(abs(dot(n, float3(0.0, 0.0, 1.0))), power));

        float3 nA = unpackNormal(sampleMap(normal, p.yz).xy);
        float3 nB = unpackNormal(sampleMap(normal, p.xz).xy);
        float bx = nB.x * (dot(n, float3(0.0, 1.0, 0.0)) >= 0.0 ? -1.0 : 1.0);
        float3 proj = float3(lerp(bx, nA.x * (dot(n, float3(1.0, 0.0, 0.0)) >= 0.0 ? 1.0 : -1.0), towardsX),
                             towardsX * (nB.y - nA.y) - nB.y, lerp(nB.z, nA.z, towardsX));
        bool alongUp = alongUp(n);
        float3 bitangent = alongUp ? float3(0.0, 1.0, 0.0) : normalize(float3(n.x * n.z, n.z * n.y, n.x * -n.x - n.y * n.y));
        float2 tangent = alongUp ? float2(1.0, 0.0) : normalize(float3(n.y, -n.x, 0.0)).xy;
        float3 world = float3(bitangent.xy * proj.y + proj.z * n.xy + tangent * proj.x,
                              bitangent.z * proj.y + proj.z * n.z);

        float2 t = sampleMap(normal, p.yx).xy;
        float3 nC = unpackNormal(t);
        float3 top = float3((asfloat(0x3672EEF5u) - t.x * asfloat(0x36F2EEF5u)) - nC.y,
                            (asfloat(0x3672EEF5u) - t.y * asfloat(0x36F2EEF5u)) + nC.x, nC.z);
        float3 blended = lerp(world, top, saturate(pow(abs(n.z), power)));
        float3 nn = normalize(float3(blended.xy * mat(EnvNormalIntensity), blended.z));

        float rough = lerp(lerp(sampleMap(roughness, p.yz).x, sampleMap(roughness, p.xz).x,
                                pow(abs(dot(n, float3(0.0, 1.0, 0.0))), power)),
                           sampleMap(roughness, p.yx).x, pow(abs(dot(n, float3(0.0, 0.0, 1.0))), power));
        float3 color = saturate(saturate(albedo) * mat(EnvAlbedoBrightness));

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = mul((float3x3)scene::view(), nn);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
