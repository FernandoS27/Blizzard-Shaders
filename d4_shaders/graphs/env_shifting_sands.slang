// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_shiftingSands`: the sub-normalized props' surface under
// drifting sand. A height map (tex108) scrolls on TEXCOORD10.zw, nudged by a
// flow map (tex10 on TEXCOORD10.xy) and by the dye's mask (on TEXCOORD11.xy,
// swaying with time); where it rises the sand flattens the normal and takes
// its colour, and the same map read again towards the sun shades it. The
// material's knobs are named Test01..08 in the game.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneShiftingSands : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), sand = i.texcoord10();
        float4 uv89 = i.texcoord11();
        float t = d4Time();
        float drift = d4Sample(tex10, float2(mat(Test02) * t + sand.x, sand.y)).x * 0.0500000007;
        float sway = (mat(Test06) * 2.0) * (sin(t) * 0.5 + 0.5) - mat(Test06);
        float shift = d4Sample(worldDyeMask, t * mat(Test03) + uv89.xy).x * sway;
        float2 at = float2(((drift + sand.z) + mat(Test01) * t) + shift, (drift + sand.w) + shift);
        float2 sun = mat(Test08) * d4ViewToWorld(d4SunDirection()).xy;
        float lit = tex108.SampleBias(d4Sampler0, at, gStatic[107].w + 4.0).x;
        float toSun = tex108.SampleBias(d4Sampler0, float2(sun.x + at.x, at.y + sun.y), gStatic[107].w + 6.0).x;
        float k = (mat(Test05) * lit) * saturate(lit - mat(Test04));
        float shadow = saturate(saturate(toSun - mat(Test04)) * toSun - k);

        D4Surface s = d4VaSubSurface(i, uv23.xy, uv01.zw, uv23.zw, uv45.xy, uv45.zw, uv89.zw, uv01.xy, uv89.xy);
        float2 texel = d4Sample(normal, mat(StandardTextureUVType) == 0.0 ? uv23.xy : uv45.zw).xy;
        float3 n = s.normal;
        s.normal = normalize(float3(0.5 - texel.x * 2.0, 0.5 - texel.y * 2.0, 1.0 - n.z) * k + n);
        float3 color = s.albedo;
        s.albedo = lerp(lerp(color, color * mat(TestColor02).xyz, shadow), (mat(Test07) * mat(TestColor).xyz) * color, k);
        return s;
    }
};
