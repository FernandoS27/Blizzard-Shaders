// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vertanim_noise_dissolve`: EnvPropFresnelNoise's glow
// under the props' dissolve (its map tex12, its direction in the bounds) and
// edge. The glow's ramp takes rampSampler, the edge's gradient gradientSampler.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropNoiseDissolve : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy, uv7 = i.texcoord8().xy;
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

        // The dissolve: the map, the direction through the bounds, the run.
        float value = lerp(1.0, d4Sample(tex12, i.texcoord12().xy).x, mat(AlphaTextureDissolveContribution));
        if (mat(EnvUseDirectionalDissolve) > 0.5)
        {
            float3 p = (i.texcoord7().xyz - d4BoundsMin().xyz) / (d4BoundsMax().xyz - d4BoundsMin().xyz);
            float along = saturate(abs(dot(p, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));
            along = mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along;
            value = lerp(1.0, along, mat(DirectionalDissolveContribution)) * value;
        }
        float run = saturate(d4AppearanceAge() * mat(Speed));
        if (mat(DissolveAnimationMethod) == 1.0)
            run = mat(AlphaDissolve);
        float progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
        float keep = value < progress ? 1.0 : 0.0;
        float edge = saturate((progress - value) * mat(DissolveEdgeHarshness));
        bool edgeOn = mat(UseDissolveEdge) > 0.5;

        float2 at = float2(saturate(glow * mat(ColorGradientUScalar)), 0.0);
        float2 g = d4GradientScale();
        float3 ramp = tex89.SampleGrad(rampSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        float3 color = lerp(d4Sample(albedo, uv).rgb, mat(EmissiveColor).xyz * ramp, saturate(glow) * mat(EmissiveColorLerp));
        color = saturate(mat(EnvAlbedoBrightness) * color);
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == 1.0)
        {
            float2 e = float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV));
            edgeColor = tex89.SampleGrad(gradientSampler, e, d4DdxCoarse(e) * g.x, d4DdyCoarse(e) * g.y).xyz;
        }

        float threshold = d4DitherThreshold(i.position().xy);
        float e = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) * glow;
        e = e > 0.00499999989 ? e : (e * 200.0 >= threshold ? 0.00499999989 : 0.0);
        e = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + e : e;

        D4Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, uv).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = d4Unexposed(e);
        s.coverage = (i.color1().x >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0) * keep;
        s.alpha = keep;
        d4PropHitFlashWith(s, d4TangentToView(d4TangentToView(s.normal, i), i), i);
        return s;
    }
};
