// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vertanim_noise_dissolve`: EnvPropFresnelNoise's glow
// under the props' dissolve (its map tex12, its direction in the bounds) and
// edge. The glow's ramp takes rampSampler, the edge's gradient gradientSampler.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropNoiseDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().xy, uv7 = i.texcoord8().xy;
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

        // The dissolve: the map, the direction through the bounds, the run.
        float value = lerp(1.0, sampleMap(tex12, i.texcoord12().xy).x, mat(AlphaTextureDissolveContribution));
        if (mat(EnvUseDirectionalDissolve) > 0.5)
        {
            float3 p = (i.texcoord7().xyz - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
            float along = saturate(abs(dot(p, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));
            along = mat(EnvFlipDirection) > 0.5 ? 1.0 - along : along;
            value = lerp(1.0, along, mat(DirectionalDissolveContribution)) * value;
        }
        float run = saturate(appearance::age() * mat(Speed));
        if (mat(DissolveAnimationMethod) == DissolveDriver.Value)
            run = mat(AlphaDissolve);
        float progress = mat(EnvUseFadeIn) > 0.5 ? run : 1.0 - run;
        float keep = value < progress ? 1.0 : 0.0;
        float edge = saturate((progress - value) * mat(DissolveEdgeHarshness));
        bool edgeOn = mat(UseDissolveEdge) > 0.5;

        float2 at = float2(saturate(glow * mat(ColorGradientUScalar)), 0.0);
        float3 ramp = sampleMapWith(tex89, rampSampler, at).xyz;
        float3 color = lerp(sampleMap(albedo, uv).rgb, mat(EmissiveColor).xyz * ramp, saturate(glow) * mat(EmissiveColorLerp));
        color = saturate(mat(EnvAlbedoBrightness) * color);
        color = helltideDesaturate(color);
        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == EdgeColor.Gradient)
        {
            float2 e = float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV));
            edgeColor = sampleMapWith(tex89, gradientSampler, e).xyz;
        }

        float threshold = ditherThreshold(i.position().xy);
        float e = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x) * glow;
        e = e > kGlowFloor ? e : (e * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);
        e = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + e : e;

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, uv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = env::unexposed(e);
        s.coverage = (fadeKept(i) ? 1.0 : 0.0) * keep;
        s.alpha = keep;
        env::propHitFlashWith(s, tangentToView(tangentToView(s.normal, i), i), i);
        return s;
    }
};
