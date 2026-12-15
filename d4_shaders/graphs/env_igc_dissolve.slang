// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' dissolving subsurface props (`IGC_LSC_lilith_shieldwingdissolve_...`,
// `IGC_LSC_1070_daggerformation_...`): EnvIgc's surface and translucency, cut away by the
// props' dissolve (graphs/env_translucency_dissolve.slang) with its coloured, glowing edge.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Which UV set each map reads, and the emissive map's glow.
public interface IIgcDissolveLayout
{
    static float2 roughnessUv(D4Interpolants i);
    static float2 metalUv(D4Interpolants i);
    static float2 aoUv(D4Interpolants i);
    static float2 maskUv(D4Interpolants i);
    static float2 albedoUv(D4Interpolants i);
    static float2 normalUv(D4Interpolants i);
    static float2 dissolveUv(D4Interpolants i);
    static float2 thicknessUv(D4Interpolants i);
    static float2 translucencyUv(D4Interpolants i);
    static float glow(D4Interpolants i);
}

/// The shield wing: the emissive map scaled by EmissiveMultiplier.
public struct IgcDissolveShieldWing : IIgcDissolveLayout
{
    public static float2 roughnessUv(D4Interpolants i) { return i.texcoord9().xy; }
    public static float2 metalUv(D4Interpolants i) { return i.texcoord10().xy; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord10().zw; }
    public static float2 maskUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 normalUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 dissolveUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 translucencyUv(D4Interpolants i) { return i.texcoord14().xy; }
    public static float glow(D4Interpolants i) { return d4Sample(tex86, i.texcoord13().xy).x * mat(EmissiveMultiplier); }
};

/// The dagger formation: the emissive map as it is, on the set ZSwitchUVsetsEmissive picks.
public struct IgcDissolveDaggers : IIgcDissolveLayout
{
    public static float2 roughnessUv(D4Interpolants i) { return i.texcoord9().xy; }
    public static float2 metalUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 maskUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 normalUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 dissolveUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord14().xy; }
    public static float2 translucencyUv(D4Interpolants i) { return i.texcoord14().zw; }
    public static float glow(D4Interpolants i)
    {
        return d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord10().xy : i.texcoord9().xy).x;
    }
};

/// The dissolve keeps a pixel twice over: once in its alpha, and again, with the vertex
/// fade's dither, in both its alpha and its glow.
public struct EnvIgcDissolve<L : IIgcDissolveLayout> : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Dissolve d = d4DissolveCentred(i, L.dissolveUv(i));
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));
        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float glow = L.glow(i);
        float emission = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
        emission = mat(ExposureCompensationEnabled) > 0.5 ? d4Unexposed(emission) : emission;
        float4 base = d4Sample(albedo, L.albedoUv(i));

        float3 edgeColor = mat(AlphaDissolveEdgeColor).xyz;
        if (mat(DissolveEdgeColorMode) == 1.0)
        {
            float2 at = float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV));
            float2 g = d4GradientScale();
            edgeColor = tex89.SampleGrad(gradientSampler, at, d4DdxCoarse(at) * g.x, d4DdyCoarse(at) * g.y).xyz;
        }
        float visible = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        float shown = visible * keep;

        D4Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, base.rgb, edge) : base.rgb;
        s.roughness = d4IgcRoughness(L.roughnessUv(i));
        s.metal = d4Sample(metal, L.metalUv(i)).x;
        s.ao = d4Sample(ao, L.aoUv(i)).x;
        s.normal = d4IgcNormal(L.normalUv(i));
        s.emission = emission * shown;
        s.coverage = visible;
        s.alpha = (lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep) * shown;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float noise = 0.0299999993 - d4DitherNoise(i.position().xy) * 0.119999997;
        float strength = saturate(max(mat(TranslucencyIntensity) * (noise + d4Sample(tex104, L.thicknessUv(i)).x),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = d4Sample(tex145, L.maskUv(i)).x > 0.5;
        return d4ThinTranslucency(on, d4Sample(tex11, L.translucencyUv(i)).rgb * strength);
    }
};
