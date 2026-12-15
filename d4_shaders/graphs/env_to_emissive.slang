// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_to_emissive_mult_mask`: the world-dyed surface turning,
// as EnvFadeTime runs, into the charred glow (EnvSceneMult's) through a band of
// the colour ramp; past the band the charred maps replace the plain ones.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneToEmissiveMultMask : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10();
        float edge = d4CharredEdge(2.0, i);
        float occlusion = d4Sample(tex120, uv8.xy).x;
        float m12 = d4Sample(tex12, uv10.xy).x;
        float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
        float burn = saturate(mask1b * 2.0 * d4Sample(tex19, uv9.zw).x);
        float aoTerm = mat(EnvStaticSimpleAO) > 0.5 ? 0.0 : (1.0 - occlusion) * 2.0 - 1.0;
        float3 charredNormal = d4UnpackNormal(d4Sample(tex47, uv8.xy).xy);
        float down = 1.0 - d4ViewToWorld(d4TangentToView(charredNormal, i)).z;
        float charred = mad(edge, burn * 2.0 - 1.0, aoTerm + edge) * 0.5 + 0.5;
        float spread = saturate(charred * ((occlusion - 1.0) * mat(EnvEmissiveMask1BInfluence) + 1.0) *
                                exp2(log2(down) * 3.0));
        float glow = pow(spread, mat(CharredPower)) * i.color0().w;
        float darkening = saturate(exp2(log2(down * 1.5) * 5.0)) * i.color0().w;

        float3 base = d4Sample(albedo, uv8.xy).rgb;
        float3 dyed = d4WorldDye(base, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv10.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base;

        float3 burnt = d4Sample(tex11, uv8.xy).rgb;
        float3 dark = lerp(mat(EnvAlbedoDarkeningColor).xyz, burnt, darkening);
        float fade = d4Sample(tex14, uv8.xy).x;
        float3 charredColor = lerp(burnt, dark * dark, fade * mat(EnvFadeTime));
        float2 at = float2(glow, 0.0);
        float2 g = d4GradientScale();
        float3 ramp = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        float3 glowing = lerp(charredColor, mat(Color).xyz * ramp, glow);

        // The transition: past 0.9 the charred glow; the ramp's band just before it.
        float t = saturate(fade + (mat(EnvFadeTime) * 2.0 - 1.0));
        float done = t < 0.899999976 ? 0.0 : 1.0;
        float k1 = saturate((t + -0.506250024) * asfloat(0x41D5554Cu));
        float k2 = saturate((t + -0.456250012) * asfloat(0x41D55558u));
        float band = k2 * k2 * (3.0 - k2 * 2.0) - k1 * k1 * (3.0 - k1 * 2.0);
        float3 albedo = lerp(lerp(color, glowing, done), ramp, band);
        float emission = lerp(band * mat(TransitionEmissiveMultiplier), saturate(glow), done);
        float charredAo = mat(EnvStaticSimpleAO) > 0.5 ? occlusion : saturate(darkening * 50.0 + 0.25);
        float m = saturate(t * 5.0);
        m = m * m * (3.0 - m * 2.0);

        float threshold = d4DitherThreshold(i.position().xy);
        emission = emission > 0.00499999989 ? emission : (emission * 200.0 >= threshold ? 0.00499999989 : 0.0);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv8.xy : float2(0.0, 0.0);
        float3 lit = saturate(mat(EnvAlbedoBrightness) * albedo);

        D4Surface s;
        s.albedo = lerp(lit, saturate(d4LumaRec709(lit)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(lerp(d4Sample(roughness, uv).x, d4Sample(tex112, uv8.xy).x, m),
                                      mat(EnvRoughnessLerp));
        s.metal = saturate(lerp(d4Sample(metal, uv).x, d4Sample(tex116, uv8.xy).x, m) * 1.20000005);
        s.ao = lerp(d4Sample(ao, d4AoUv(uv, uv9.xy, uv8.zw)).x, charredAo, m);
        s.normal = lerp(d4UnpackNormal(d4Sample(normal, uv).xy), charredNormal, m);
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * emission;
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = 1.0;
        return s;
    }
};
