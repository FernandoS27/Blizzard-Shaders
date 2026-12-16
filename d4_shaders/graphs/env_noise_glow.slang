// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertanim_noise`: the props' fresnel-noise glow
// (EnvPropFresnelNoise, graphs/env_emissive.slang) without their hit flash.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneFresnelNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord8().xy, uv7 = i.texcoord7().xy;
        float fresnel = env::mapFresnel(uv, i);

        float t = scene::time() * mat(Speed1);
        float n = sampleMap(tex19, uv7 - t * float2(0.899999976, 1.05299997)).x * 2.0 *
                  sampleMap(tex19, t + uv7 * 1.10000002).x;
        float noise = saturate(pow(n, mat(Power)));
        float channel = 0.0;
        if (mat(VertexColorChannel) == ColorChannel.Red)
            channel = i.color0().x;
        else if (mat(VertexColorChannel) == ColorChannel.Green)
            channel = i.color0().y;
        else if (mat(VertexColorChannel) == ColorChannel.Blue)
            channel = i.color0().z;
        float add = clamp(mat(EmissiveAddMultiplier) * (mat(Bias) + (1.0 - channel) * 0.5), 0.0,
                          mat(EmissiveAddMultiplier));
        float glow = (mat(VertexColorEmissive) > 0.5 ? add : 0.0) +
                     sampleMap(tex86, uv).x * (mat(EmissiveMin) + noise * fresnel) * mat(EmissiveMultiplier);

        float2 at = float2(saturate(glow * mat(ColorGradientUScalar)), 0.0);
        float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
        float3 color = lerp(sampleMap(albedo, uv).rgb, mat(EmissiveColor).xyz * ramp, saturate(glow) * mat(EmissiveColorLerp));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = ditherThreshold(i.position().xy);
        float e = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) * glow;
        e = e > kGlowFloor ? e : (e * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, uv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = env::unexposed(e);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};
