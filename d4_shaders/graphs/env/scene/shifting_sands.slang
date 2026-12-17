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

#include "prelude.slangh"
__include "graphs/env/prop/va_sub";

/// The sands' sets: env::sceneDyedUvs on TEXCOORD7-9 and 11, the sand's own on 10.
struct ShiftingSandsLayout
{
    static env::OwnUvs uvs(Interpolants i)
    {
        return env::sceneDyedUvs(i.texcoord7(), i.texcoord8(), i.texcoord9(), i.texcoord11());
    }

    /// The drift's UV (xy) and the sand's (zw).
    static float4 sand(Interpolants i) { return i.texcoord10(); }
};

public struct EnvSceneShiftingSands : IGraph
{
    static const float kDriftScale = 0.05;
    /// The sand's and the sun's samples' mip biases.
    static const float kSandBias = 4.0;
    static const float kSunBias = 6.0;

    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = ShiftingSandsLayout.uvs(i);
        float4 sand = ShiftingSandsLayout.sand(i);
        float time = scene::time();
        float drift = sampleMap(env::driftMap, float2(mat(Test02) * time + sand.x, sand.y)).x * kDriftScale;
        float sway = (mat(Test06) * 2.0) * (sin(time) * 0.5 + 0.5) - mat(Test06);
        float shift = sampleMap(worldDyeMask, time * mat(Test03) + uv.maps.dyeMask).x * sway;
        float2 at = float2(((drift + sand.z) + mat(Test01) * time) + shift, (drift + sand.w) + shift);
        float2 sun = mat(Test08) * viewToWorld(scene::sunDirection()).xy;
        float lit = env::sandMap.SampleBias(d4Sampler0, at, scene::mipBias() + kSandBias).x;
        float toSun = env::sandMap.SampleBias(d4Sampler0, float2(sun.x + at.x, at.y + sun.y), scene::mipBias() + kSunBias).x;
        float k = (mat(Test05) * lit) * saturate(lit - mat(Test04));
        float shadow = saturate(saturate(toSun - mat(Test04)) * toSun - k);

        Surface s = env::vaSubSurface(i, uv);
        float2 texel = sampleMap(normal, mat(StandardTextureUVType) == UvSet.First ? uv.maps.albedo : uv.normal).xy;
        float3 n = s.normal;
        s.normal = normalize(float3(0.5 - texel.x * 2.0, 0.5 - texel.y * 2.0, 1.0 - n.z) * k + n);
        float3 color = s.albedo;
        s.albedo = lerp(lerp(color, color * mat(TestColor02).xyz, shadow), (mat(Test07) * mat(TestColor).xyz) * color, k);
        return s;
    }
};
