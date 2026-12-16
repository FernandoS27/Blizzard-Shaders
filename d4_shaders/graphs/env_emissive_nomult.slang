// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emissive_nomult_doublesided`: one UV set; an emissive map
// that pulses inside a sphere, brightening the albedo it glows through.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneEmissiveNoMultDoubleSided : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        // TEXCOORD7 is the pixel's place in the object, TEXCOORD8.w its pulse's speed.
        float speed = i.texcoord8().w * 1.5 + 0.5;
        float3 d = float3(mat(SphereMaskX), mat(SphereMaskY), mat(SphereMaskZ)) - i.texcoord7().xyz;
        float dist = sqrt(d.y * d.y + d.z * d.z + d.x * d.x);
        float pulse = cos(scene::time() * speed) * 0.3 + 0.6;
        float glow = (1.0 - saturate(dist / mat(SphereMaskRadius))) * pulse * sampleMap(tex86, uv).x;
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
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * emission;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
