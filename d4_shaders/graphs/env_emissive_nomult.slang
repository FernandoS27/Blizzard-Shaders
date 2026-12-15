// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_emissive_nomult_doublesided`: one UV set; an emissive map
// that pulses inside a sphere, brightening the albedo it glows through.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneEmissiveNoMultDoubleSided : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        // TEXCOORD7 is the pixel's place in the object, TEXCOORD8.w its pulse's speed.
        float speed = i.texcoord8().w * 1.5 + 0.5;
        float3 d = float3(mat(SphereMaskX), mat(SphereMaskY), mat(SphereMaskZ)) - i.texcoord7().xyz;
        float dist = sqrt(d.y * d.y + d.z * d.z + d.x * d.x);
        float pulse = cos(d4Time() * speed) * 0.3 + 0.6;
        float glow = (1.0 - saturate(dist / mat(SphereMaskRadius))) * pulse * d4Sample(tex86, uv).x;
        float3 base = d4Sample(albedo, uv).xyz;
        float3 color = saturate(mat(EnvAlbedoBrightness) * lerp(base, saturate(base * 2.0), saturate(glow)));

        float emission = mat(EmissiveMultiplier) * glow;
        float faint = emission * 200.0 >= d4DitherThreshold(i.position().xy) ? 0.00499999989 : 0.0;
        emission = emission > 0.00499999989 ? emission : faint;

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, uv).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * emission;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
