// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The charred glow's other scene programs (d4MultMask's): the mask's alpha-tested
// variant, the glow without an emissive map (`_emissive_mult`), and the
// `_emissive_nomult` glow whose colour ramp runs along its own row.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `scene_def_gbuff_emissive_mult_mask_alphatest`: EnvSceneMultMask without a
/// metalness map, its alpha untested.
public struct EnvSceneMultMaskOpaque : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float darkening;
        D4Surface s = d4MultMaskBare(i, darkening);
        s.ao = mat(EnvStaticSimpleAO) > 0.5 ? s.ao : saturate(darkening * 50.0 + 0.25);
        return s;
    }
};

/// The charred glow's pulsing distance from the local point, 1 at it.
float d4CharredEdge(float speed, D4Interpolants i)
{
    float pulse = cos(d4Time() * speed) * 0.200000003 + 0.800000012;
    float3 p = pulse * i.texcoord7().xyz * mat(EdgeGlowMultiplier);
    float3 d = float3(mat(LocalOffsetX), mat(LocalOffsetY), mat(LocalOffsetZ)) - p;
    return 1.0 - saturate(sqrt((d.z * d.z + d.y * d.y) + d.x * d.x));
}

/// `scene_def_gbuff_emissive_mult`: the vertex colour's w is the glow's map, and
/// the albedo darkens to its own square, with no mask-1B occlusion term.
public struct EnvSceneMult : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9();
        float edge = d4CharredEdge(2.0, i);
        float occlusion = d4Sample(ao, uv8.xy).x;
        float m12 = d4Sample(tex12, uv9.xy).x;
        float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
        float burn = saturate(mask1b * 2.0 * d4Sample(tex19, uv8.zw).x);
        float aoTerm = mat(EnvStaticSimpleAO) > 0.5 ? 0.0 : (1.0 - occlusion) * 2.0 - 1.0;
        float3 n = d4UnpackNormal(d4Sample(normal, uv8.xy).xy);
        float down = 1.0 - d4ViewToWorld(d4TangentToView(n, i)).z;
        float charred = mad(edge, burn * 2.0 - 1.0, aoTerm + edge) * 0.5 + 0.5;
        float spread = saturate(charred * exp2(log2(down) * 3.0));
        float glow = pow(spread, mat(CharredPower)) * i.color0().w;
        float darkening = saturate(exp2(log2(down * 1.5) * 5.0)) * i.color0().w;

        float3 dark = d4Sample(albedo, uv8.xy).rgb * darkening;
        float2 at = float2(glow, 0.0);
        float2 g = d4GradientScale();
        float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        float3 color = saturate(lerp(dark * dark, mat(Color).xyz * ramp, glow) * mat(EnvAlbedoBrightness));

        float threshold = d4DitherThreshold(i.position().xy);
        glow = saturate(glow);
        glow = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv8.xy).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv8.xy).x * 1.20000005);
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
public struct EnvSceneEmissiveNoMult : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10();
        float edge = d4CharredEdge(1.5, i);
        float burn = saturate(d4Sample(tex12, uv10.zw).x * 2.0 * d4Sample(tex19, uv10.xy).x);
        float aoTerm = d4Sample(ao, uv8.zw).x * -4.0 + 3.0;
        float3 n = d4UnpackNormal(d4Sample(normal, uv9.zw).xy);
        float down = 1.0 - d4ViewToWorld(d4TangentToView(n, i)).z;
        float charred = (aoTerm + edge) + edge * (burn * 2.0 - 1.0);
        float slope = exp2(log2(down) * 3.0);
        float glow = saturate(slope * (charred * 0.5 + 0.5));

        float2 at = float2((charred * 0.625 + 0.625) * saturate(slope), mat(ColorGradientV));
        float2 g = d4GradientScale();
        float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        float3 color = saturate(lerp(d4Sample(albedo, uv9.xy).rgb, mat(Color).xyz * ramp, glow) *
                                mat(EnvAlbedoBrightness));

        float threshold = d4DitherThreshold(i.position().xy);
        float emission = mat(EmissiveMultiplier) * glow;
        emission = emission > 0.00499999989 ? emission : (emission * 200.0 >= threshold ? 0.00499999989 : 0.0);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, i.texcoord11().xy).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv8.xy).x * 1.20000005);
        s.ao = saturate(saturate(exp2(log2(down * 1.5) * 5.0)) * 50.0 + 0.25);
        s.normal = n;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * emission;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = 1.0;
        return s;
    }
};
