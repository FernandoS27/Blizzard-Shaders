// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_vertanim_noise_dissolve`: EnvPropFresnelNoise's glow
// under the props' dissolve (its own map, its direction in the bounds) and edge.
// The glow's ramp takes rampSampler, the edge's gradient gradientSampler.

#include "prelude.slangh"

/// The object position, the noise's UV, the maps' and the dissolve map's.
struct NoiseDissolveUvs
{
    float3 objectPos;
    float2 noise, maps, dissolve;

    __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        noise = i.texcoord8().xy;
        maps = i.texcoord9().xy;
        dissolve = i.texcoord12().xy;
    }
}

public struct EnvPropNoiseDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        NoiseDissolveUvs at = NoiseDissolveUvs(i);
        float2 uv = at.maps;
        float fresnel = env::mapFresnel(uv, i);

        float noise = saturate(pow(env::scrollingNoise(at.noise), mat(Power)));
        float channel = 0.0;
        if (mat(VertexColorChannel) == ColorChannel.Red)
            channel = i.color0().x;
        else if (mat(VertexColorChannel) == ColorChannel.Green)
            channel = i.color0().y;
        else if (mat(VertexColorChannel) == ColorChannel.Blue)
            channel = i.color0().z;
        float add = clamp(mat(EmissiveAddMultiplier) * (mat(Bias) + (1.0 - channel) * 0.5), 0.0,
                          mat(EmissiveAddMultiplier));
        float glow = (matOn(VertexColorEmissive) ? add : 0.0) +
                     sampleMap(emissiveMaskMap, uv).x * (mat(EmissiveMin) + noise * fresnel) * mat(EmissiveMultiplier);

        // The dissolve: the map, the direction through the bounds, the run.
        float value = lerp(1.0, sampleMap(env::noiseDissolveMap, at.dissolve).x, mat(AlphaTextureDissolveContribution));
        if (matOn(EnvUseDirectionalDissolve))
        {
            float3 p = boundsUvw(at.objectPos);
            float along = saturate(abs(dot(p, float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)))));
            along = matOn(EnvFlipDirection) ? 1.0 - along : along;
            value = lerp(1.0, along, mat(DirectionalDissolveContribution)) * value;
        }
        float run = saturate(appearance::age() * mat(Speed));
        if (mat(DissolveAnimationMethod) == DissolveDriver.Value)
            run = mat(AlphaDissolve);
        float progress = matOn(EnvUseFadeIn) ? run : 1.0 - run;
        float keep = value < progress ? 1.0 : 0.0;
        float edge = saturate((progress - value) * mat(DissolveEdgeHarshness));
        bool edgeOn = matOn(UseDissolveEdge);

        float2 rampAt = float2(saturate(glow * mat(ColorGradientUScalar)), 0.0);
        float3 ramp = sampleMapWith(env::rampMap, rampSampler, rampAt).xyz;
        float3 color = lerp(sampleMap(albedo, uv).rgb, mat(EmissiveColor).xyz * ramp, saturate(glow) * mat(EmissiveColorLerp));
        color = saturate(mat(EnvAlbedoBrightness) * color);
        color = helltideDesaturate(color);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        float threshold = ditherThreshold(i.position().xy);
        float e = dayNightEmissive() * glow;
        e = e > kGlowFloor ? e : (e * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);
        e = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + e : e;

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, uv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = unexposed(e);
        s.coverage = (fadeKept(i) ? 1.0 : 0.0) * keep;
        s.alpha = keep;
        env::propHitFlashWith(s, tangentToView(tangentToView(s.normal, i), i), i);
        return s;
    }
};
