// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_glass_scroll_emissive` (and its scene twin): EnvGlass on
// other UV sets, without the brightness and Helltide, and with a highlight
// swept across the bounds' y and z (a mask, tex204, coloured by tex89).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// d4Glass with the albedo on TEXCOORD9 and the other normal set on TEXCOORD10.zw.
D4Glass d4GlassAt9(D4Interpolants i)
{
    bool standard = mat(StandardTextureUVType) == 0.0;
    float2 uv = i.texcoord9().xy;
    D4Glass g;
    g.base = d4Sample(albedo, uv);
    g.normal = d4UnpackNormal(d4Sample(normal, standard ? uv : i.texcoord10().zw).xy);
    float d = dot(normalize(normalize(-i.viewPosition())), normalize(d4TangentToView(g.normal, i)));
    float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
    g.fresnel = saturate(exp2(log2((1.0 - d) - (abs(d) - d) * doubleSided) * mat(FresnelPower)) * mat(FresnelSlope));
    g.exponent = (mat(EmissiveMultiplierSun) + 2.0) + mat(EmissiveMultiplier);
    g.glass = saturate(exp2(log2(d4Sample(tex108, uv).x) * g.exponent));
    return g;
}

/// The highlight mask's UV: @p at (the bounds' y and z) turned about its centre
/// and swept by the clock, a third of each axis repeated three times.
float2 d4GlassScrollUv(float2 at)
{
    // The game's degrees to radians, an ulp above the nearest float.
    float angle = mat(EmissiveDistortionUVRotate) * asfloat(0x3C8EFA36u);
    float2 p = at - 0.5;
    float period = mat(TimeOffset) + 1.0;
    float sweep = ((-1.0 - mat(TimeOffset) * 0.5) + frac(d4Time() * mat(HighlightScrollSpeed) / period) * period) * 2.0 +
                  1.5;
    float u = clamp(mat(EmissiveDistortionUVMulV) * (sweep + dot(p, float2(cos(angle), -sin(angle)))) -
                        (mat(EmissiveDistortionUVMulV) - 1.0) * 0.5,
                    0.0, 1.0);
    float v = clamp(mat(EmissiveDistortionUVMulU) * (sweep + dot(p, float2(sin(angle), cos(angle)))) -
                        (mat(EmissiveDistortionUVMulU) - 1.0) * 0.5,
                    0.0, 1.0);
    return saturate(frac(float2(u, v) * 0.333333343) * 3.0);
}

public struct EnvGlassScroll : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        bool standard = mat(StandardTextureUVType) == 0.0;
        float2 uv = i.texcoord9().xy;
        D4Glass g = d4GlassAt9(i);
        float a = g.base.a;
        float3 dyed = d4WorldDye(g.base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord11().zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : g.base.rgb;

        float3 tint = mat(TranslucencyColor).xyz;
        float3 lit = saturate(tint * g.exponent * color) * (g.glass * a);
        float3 through = (g.glass * (1.0 - a)) * tint;
        float3 clear = ((1.0 - g.glass) * a) * color;

        float3 n = d4TangentToView(g.normal, i);
        float glint = saturate(saturate(d4SunStrength() * 0.00999999978) * 0.100000001 *
                               exp2(log2(1.0 - dot(d4SunDirection(), n)) * 10.0));
        float rim = (1.0 - g.fresnel) * mat(EmissiveMultiplier);
        float glow = g.glass * (glint * mat(EmissiveMultiplierSun) + rim) * d4Sample(tex86, i.texcoord11().xy).x;
        float2 at = (i.texcoord7().yz - d4BoundsMin().yz) / (d4BoundsMax().yz - d4BoundsMin().yz);
        float highlight = mat(EmissiveAddMultiplier) * glow * d4Sample(tex204, d4GlassScrollUv(at)).x;
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = clear + through + lit + d4Sample(tex89, at).xyz * highlight;
        s.roughness = d4Sample(roughness, standard ? uv : i.texcoord12().xy).x;
        s.metal = d4Sample(metal, standard ? uv : i.texcoord8().xy).x;
        s.ao = d4Sample(ao, d4AoUv(standard ? uv : i.texcoord8().zw, i.texcoord9().zw, i.texcoord10().xy)).x;
        s.normal = g.normal;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * (highlight + glow);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = saturate(saturate(rim - 1.0) + a);
        return s;
    }

    /// EnvGlass's light passing through.
    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        D4Glass g = d4GlassAt9(i);
        float4 w = float4(0.0, 0.0, 0.0, 0.0);
        if (saturate(g.glass * (1.0 - g.fresnel) - mat(EmissiveMultiplier)) >= d4DitherNoise(i.position().xy) * 0.25 + 0.375)
            w = d4ClearLight((g.glass * g.base.a) * mat(TranslucencyColor).xyz);
        return w;
    }
};
