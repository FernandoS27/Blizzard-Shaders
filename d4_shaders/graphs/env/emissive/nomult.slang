// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emissive_nomult_doublesided`: one UV set; an emissive map
// that pulses inside a sphere, brightening the albedo it glows through.

#include "prelude.slangh"
__include "graphs/env/emissive/emissive";

public struct EnvSceneEmissiveNoMultDoubleSided : IGraph
{
    /// The pulse's depth about its mean.
    static const float kPulseDepth = 0.3;
    static const float kPulseMean = 0.6;

    public static Surface evaluate(Interpolants i)
    {
        PulsingUvs at = PulsingUvs(i);
        float2 uv = at.maps;
        float speed = at.speed * env::kPulseSeedRate + 0.5;
        float3 d = float3(mat(SphereMaskX), mat(SphereMaskY), mat(SphereMaskZ)) - at.objectPos;
        float dist = sqrt(d.y * d.y + d.z * d.z + d.x * d.x);
        float pulse = cos(scene::time() * speed) * kPulseDepth + kPulseMean;
        float glow = (1.0 - saturate(dist / mat(SphereMaskRadius))) * pulse * sampleMap(emissiveMaskMap, uv).x;
        float3 base = sampleMap(albedo, uv).xyz;
        float3 color = saturate(mat(EnvAlbedoBrightness) * lerp(base, saturate(base * 2.0), saturate(glow)));

        float emission = mat(EmissiveMultiplier) * glow;
        float faint = emission * kInvGlowFloor >= ditherThreshold(i.position().xy) ? kGlowFloor : 0.0;
        emission = emission > kGlowFloor ? emission : faint;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, uv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = inverseExposure() * emission;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
