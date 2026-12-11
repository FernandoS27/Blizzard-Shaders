// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertanim_noise`: the props' fresnel-noise glow
// (EnvPropFresnelNoise, graphs/env_emissive.slang) without their hit flash.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneFresnelNoise : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().xy, uv7 = i.texcoord7().xy;
        float fresnel = d4MapFresnel(uv, i);

        float t = d4Time() * mat(Speed1);
        float n = d4Sample(tex19, uv7 - t * float2(0.899999976, 1.05299997)).x * 2.0 *
                  d4Sample(tex19, t + uv7 * 1.10000002).x;
        float noise = saturate(pow(n, mat(Power)));
        float channel = 0.0;
        if (mat(VertexColorChannel) == 0.0)
            channel = i.color0().x;
        else if (mat(VertexColorChannel) == 1.0)
            channel = i.color0().y;
        else if (mat(VertexColorChannel) == 2.0)
            channel = i.color0().z;
        float add = clamp(mat(EmissiveAddMultiplier) * (mat(Bias) + (1.0 - channel) * 0.5), 0.0,
                          mat(EmissiveAddMultiplier));
        float glow = (mat(VertexColorEmissive) > 0.5 ? add : 0.0) +
                     d4Sample(tex86, uv).x * (mat(EmissiveMin) + noise * fresnel) * mat(EmissiveMultiplier);

        float2 at = float2(saturate(glow * mat(ColorGradientUScalar)), 0.0);
        float2 g = d4GradientScale();
        float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        float3 color = lerp(d4Sample(albedo, uv).rgb, mat(EmissiveColor).xyz * ramp, saturate(glow) * mat(EmissiveColorLerp));
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float threshold = d4DitherThreshold(i.position().xy);
        float e = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) * glow;
        e = e > 0.00499999989 ? e : (e * 200.0 >= threshold ? 0.00499999989 : 0.0);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, uv).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = d4Unexposed(e);
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};
