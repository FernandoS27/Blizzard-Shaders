// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_triplanar_noAlbedo_dirShrink`: a flat colour over a normal
// and roughness projected on the world's three planes, shrinking away (cut
// against the blue noise) where the normal turns from a direction.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvTriplanarShrink : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 p = mat(EnvWorldProjectionTiling) * d4WorldPosition(i);
        float3 n = d4ViewToWorld(i.viewNormal());
        float power = mat(EnvWorldProjectionMaskPower);
        float towardsX = saturate(pow(abs(n.x), power));

        // The YZ and XZ planes, set in a frame about world up as EnvLayered1Bidirectional's.
        float3 nA = d4UnpackNormal(d4Sample(normal, p.yz).xy);
        float3 nB = d4UnpackNormal(d4Sample(normal, p.xz).xy);
        float bx = nB.x * (dot(n, float3(0.0, 1.0, 0.0)) >= 0.0 ? -1.0 : 1.0);
        float3 proj = float3(lerp(bx, nA.x * (dot(n, float3(1.0, 0.0, 0.0)) >= 0.0 ? 1.0 : -1.0), towardsX),
                             towardsX * (nB.y - nA.y) - nB.y, lerp(nB.z, nA.z, towardsX));
        bool alongUp = abs(dot(n, float3(0.0, 0.0, 1.0))) >= 0.999899983;
        float3 bitangent = alongUp ? float3(0.0, 1.0, 0.0) : normalize(float3(n.x * n.z, n.z * n.y, n.x * -n.x - n.y * n.y));
        float2 tangent = alongUp ? float2(1.0, 0.0) : normalize(float3(n.y, -n.x, 0.0)).xy;
        float3 world = float3(bitangent.xy * proj.y + proj.z * n.xy + tangent * proj.x,
                              bitangent.z * proj.y + proj.z * n.z);

        // The XY plane's, its axes swapped and turned a hair (the game's folded constants).
        float2 t = d4Sample(normal, p.yx).xy;
        float3 nC = d4UnpackNormal(t);
        float3 top = float3((asfloat(0x3672EEF5u) - t.x * asfloat(0x36F2EEF5u)) - nC.y,
                            (asfloat(0x3672EEF5u) - t.y * asfloat(0x36F2EEF5u)) + nC.x, nC.z);
        float3 blended = lerp(world, top, saturate(pow(abs(n.z), power)));
        float3 nn = normalize(float3(blended.xy * mat(EnvNormalIntensity), blended.z));

        float rough = lerp(lerp(d4Sample(roughness, p.yz).x, d4Sample(roughness, p.xz).x,
                                pow(abs(dot(n, float3(0.0, 1.0, 0.0))), power)),
                           d4Sample(roughness, p.yx).x, pow(abs(dot(n, float3(0.0, 0.0, 1.0))), power));
        float3 color = saturate(saturate(mat(Color).xyz) * mat(EnvAlbedoBrightness));

        float noise = d4DitherNoise(i.position().xy);
        float threshold = d4DitherThreshold(i.position().xy);
        float facing = dot(n, float3(mat(EnvShrinkDirX), mat(EnvShrinkDirY), mat(EnvShrinkDirZ)));
        float fade = pow(saturate(pow(facing, mat(ShrinkDirectionalPower)) + mat(ShrinkDirectionalBias)), mat(EnvFadePower));
        float glow = 0.0;

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(saturate(rough), mat(EnvRoughnessLerp));
        s.metal = d4EncodeMetal(0.0);
        s.ao = 1.0;
        s.normal = mul((float3x3)d4View(), nn);
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold) * (fade < noise ? 0.0 : 1.0);
        s.alpha = 1.0;
        return s;
    }
};
