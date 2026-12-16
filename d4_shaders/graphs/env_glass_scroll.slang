// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_glass_scroll_emissive` (and its scene twin): EnvGlass on
// other UV sets, without the brightness and Helltide, and with a highlight
// swept across the bounds' y and z (a mask, tex204, coloured by tex89).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// glass with the albedo on TEXCOORD9 and the other normal set on TEXCOORD10.zw.
Glass glassAt9(Interpolants i)
{
    bool standard = mat(StandardTextureUVType) == UvSet.First;
    float2 uv = i.texcoord9().xy;
    Glass g;
    g.base = sampleMap(albedo, uv);
    g.normal = unpackNormal(sampleMap(normal, standard ? uv : i.texcoord10().zw).xy);
    float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(tangentToView(g.normal, i)));
    float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
    g.fresnel = saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
    g.exponent = (mat(EmissiveMultiplierSun) + 2.0) + mat(EmissiveMultiplier);
    g.glass = saturate(powExp2(sampleMap(tex108, uv).x, g.exponent));
    return g;
}

/// The highlight mask's UV: @p at (the bounds' y and z) turned about its centre
/// and swept by the clock, a third of each axis repeated three times.
float2 glassScrollUv(float2 at)
{
    // The game's degrees to radians, an ulp above the nearest float.
    float angle = mat(EmissiveDistortionUVRotate) * asfloat(0x3C8EFA36u);
    float2 p = at - 0.5;
    float period = mat(TimeOffset) + 1.0;
    float sweep = ((-1.0 - mat(TimeOffset) * 0.5) + frac(scene::time() * mat(HighlightScrollSpeed) / period) * period) * 2.0 +
                  1.5;
    float u = clamp(mat(EmissiveDistortionUVMulV) * (sweep + dot(p, float2(cos(angle), -sin(angle)))) -
                        (mat(EmissiveDistortionUVMulV) - 1.0) * 0.5,
                    0.0, 1.0);
    float v = clamp(mat(EmissiveDistortionUVMulU) * (sweep + dot(p, float2(sin(angle), cos(angle)))) -
                        (mat(EmissiveDistortionUVMulU) - 1.0) * 0.5,
                    0.0, 1.0);
    return saturate(frac(float2(u, v) * 0.333333343) * 3.0);
}
} // namespace diablo4::env

public struct EnvGlassScroll : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        bool standard = mat(StandardTextureUVType) == UvSet.First;
        float2 uv = i.texcoord9().xy;
        env::Glass g = env::glassAt9(i);
        float a = g.base.a;
        float3 dyed = env::worldDyed(g.base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord11().zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : g.base.rgb;

        float3 tint = mat(TranslucencyColor).xyz;
        float3 lit = saturate(tint * g.exponent * color) * (g.glass * a);
        float3 through = (g.glass * (1.0 - a)) * tint;
        float3 clear = ((1.0 - g.glass) * a) * color;

        float3 n = tangentToView(g.normal, i);
        float glint = saturate(saturate(scene::sunStrength() * 0.00999999978) * 0.100000001 *
                               powExp2(1.0 - dot(scene::sunDirection(), n), 10.0));
        float rim = (1.0 - g.fresnel) * mat(EmissiveMultiplier);
        float glow = g.glass * (glint * mat(EmissiveMultiplierSun) + rim) * sampleMap(tex86, i.texcoord11().xy).x;
        float2 at = (i.texcoord7().yz - actor::boundsMin().yz) / (actor::boundsMax().yz - actor::boundsMin().yz);
        float highlight = mat(EmissiveAddMultiplier) * glow * sampleMap(tex204, env::glassScrollUv(at)).x;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = clear + through + lit + sampleMap(tex89, at).xyz * highlight;
        s.roughness = sampleMap(roughness, standard ? uv : i.texcoord12().xy).x;
        s.metal = sampleMap(metal, standard ? uv : i.texcoord8().xy).x;
        s.ao = sampleMap(ao, env::occlusionUv(standard ? uv : i.texcoord8().zw, i.texcoord9().zw, i.texcoord10().xy)).x;
        s.normal = g.normal;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * (highlight + glow);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(saturate(rim - 1.0) + a);
        return s;
    }

    /// EnvGlass's light passing through.
    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Glass g = env::glassAt9(i);
        float4 w = float4(0.0, 0.0, 0.0, 0.0);
        if (saturate(g.glass * (1.0 - g.fresnel) - mat(EmissiveMultiplier)) >= ditherNoise(i.position().xy) * 0.25 + 0.375)
            w = env::clearLight((g.glass * g.base.a) * mat(TranslucencyColor).xyz);
        return w;
    }
};
