// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The charred glow's other scene programs (env::multMask's): the mask's alpha-tested
// variant, the glow without an emissive map (`_emissive_mult`), and the
// `_emissive_nomult` glow whose colour ramp runs along its own row.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `scene_def_gbuff_emissive_mult_mask_alphatest`: EnvSceneMultMask without a
/// metalness map, its alpha untested.
public struct EnvSceneMultMaskOpaque : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float darkening;
        Surface s = env::multMaskBare(i, darkening);
        s.ao = mat(EnvStaticSimpleAO) > 0.5 ? s.ao : saturate(darkening * 50.0 + 0.25);
        return s;
    }
};

namespace diablo4::env
{
/// The charred glow's pulsing distance from the local point, 1 at it.
float charredEdge(float speed, Interpolants i)
{
    float pulse = cos(scene::time() * speed) * 0.200000003 + 0.800000012;
    float3 p = pulse * i.texcoord7().xyz * mat(EdgeGlowMultiplier);
    float3 d = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - p;
    return 1.0 - saturate(sqrt((d.z * d.z + d.y * d.y) + d.x * d.x));
}
} // namespace diablo4::env

/// `scene_def_gbuff_emissive_mult`: the vertex colour's w is the glow's map, and
/// the albedo darkens to its own square, with no mask-1B occlusion term.
public struct EnvSceneMult : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float edge = env::charredEdge(2.0, i);
        float occlusion = sampleMap(ao, uv8.xy).x;
        float m12 = sampleMap(tex12, uv9.xy).x;
        float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
        float burn = saturate(mask1b * 2.0 * sampleMap(tex19, uv8.zw).x);
        float aoTerm = mat(EnvStaticSimpleAO) > 0.5 ? 0.0 : (1.0 - occlusion) * 2.0 - 1.0;
        float3 n = unpackNormal(sampleMap(normal, uv8.xy).xy);
        float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
        float charred = mad(edge, burn * 2.0 - 1.0, aoTerm + edge) * 0.5 + 0.5;
        float spread = saturate(charred * powExp2(down, 3.0));
        float glow = pow(spread, mat(CharredPower)) * i.color0().w;
        float darkening = downDarkening(down) * i.color0().w;

        float3 dark = sampleMap(albedo, uv8.xy).rgb * darkening;
        float2 at = float2(glow, 0.0);
        float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
        float3 color = saturate(lerp(dark * dark, mat(Color).xyz * ramp, glow) * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        glow = saturate(glow);
        glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv8.xy).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv8.xy).x);
        s.ao = mat(EnvStaticSimpleAO) > 0.5 ? occlusion : saturate(darkening * 50.0 + 0.25);
        s.normal = n;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_emissive_nomult`: the charred glow on its own sets, scaled by
/// EmissiveMultiplier; its colour ramp is read at ColorGradientV along a curve of
/// its own, and the occlusion follows the darkening alone.
public struct EnvSceneEmissiveNoMult : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10();
        float edge = env::charredEdge(1.5, i);
        float burn = saturate(sampleMap(tex12, uv10.zw).x * 2.0 * sampleMap(tex19, uv10.xy).x);
        float aoTerm = sampleMap(ao, uv8.zw).x * -4.0 + 3.0;
        float3 n = unpackNormal(sampleMap(normal, uv9.zw).xy);
        float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
        float charred = (aoTerm + edge) + edge * (burn * 2.0 - 1.0);
        float slope = powExp2(down, 3.0);
        float glow = saturate(slope * (charred * 0.5 + 0.5));

        float2 at = float2((charred * 0.625 + 0.625) * saturate(slope), mat(ColorGradientV));
        float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
        float3 color = saturate(lerp(sampleMap(albedo, uv9.xy).rgb, mat(Color).xyz * ramp, glow) *
                                mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        float emission = mat(EmissiveMultiplier) * glow;
        emission = emission > kGlowFloor ? emission : (emission * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, i.texcoord11().xy).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv8.xy).x);
        s.ao = saturate(downDarkening(down) * 50.0 + 0.25);
        s.normal = n;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * emission;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = 1.0;
        return s;
    }
};
