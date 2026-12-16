// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' dissolving subsurface props (`IGC_LSC_lilith_shieldwingdissolve_...`,
// `IGC_LSC_1070_daggerformation_...`): EnvIgc's surface and translucency, cut away by the
// props' dissolve (graphs/env_translucency_dissolve.slang) with its coloured, glowing edge.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Which UV set each map reads, and the emissive map's glow.
public interface IIgcDissolveLayout
{
    static float2 roughnessUv(Interpolants i);
    static float2 metalUv(Interpolants i);
    static float2 aoUv(Interpolants i);
    static float2 maskUv(Interpolants i);
    static float2 albedoUv(Interpolants i);
    static float2 normalUv(Interpolants i);
    static float2 dissolveUv(Interpolants i);
    static float2 thicknessUv(Interpolants i);
    static float2 translucencyUv(Interpolants i);
    static float glow(Interpolants i);
}

/// The shield wing: the emissive map scaled by EmissiveMultiplier.
public struct IgcDissolveShieldWing : IIgcDissolveLayout
{
    public static float2 roughnessUv(Interpolants i) { return i.texcoord9().xy; }
    public static float2 metalUv(Interpolants i) { return i.texcoord10().xy; }
    public static float2 aoUv(Interpolants i) { return i.texcoord10().zw; }
    public static float2 maskUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 albedoUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 normalUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 dissolveUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 thicknessUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 translucencyUv(Interpolants i) { return i.texcoord14().xy; }
    public static float glow(Interpolants i) { return sampleMap(tex86, i.texcoord13().xy).x * mat(EmissiveMultiplier); }
};

/// The dagger formation: the emissive map as it is, on the set ZSwitchUVsetsEmissive picks.
public struct IgcDissolveDaggers : IIgcDissolveLayout
{
    public static float2 roughnessUv(Interpolants i) { return i.texcoord9().xy; }
    public static float2 metalUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 aoUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 maskUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 albedoUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 normalUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 dissolveUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 thicknessUv(Interpolants i) { return i.texcoord14().xy; }
    public static float2 translucencyUv(Interpolants i) { return i.texcoord14().zw; }
    public static float glow(Interpolants i)
    {
        return sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord10().xy : i.texcoord9().xy).x;
    }
};

/// The dissolve keeps a pixel twice over: once in its alpha, and again, with the vertex
/// fade's dither, in both its alpha and its glow.
public struct EnvIgcDissolve<L : IIgcDissolveLayout> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Dissolve d = env::dissolveCentred(i, L.dissolveUv(i));
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));
        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float glow = L.glow(i);
        float emission = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
        emission = mat(ExposureCompensationEnabled) > 0.5 ? env::unexposed(emission) : emission;
        float4 base = sampleMap(albedo, L.albedoUv(i));

        float3 edgeColor = env::dissolveEdgeColor(edge);
        float visible = ditherVisible(i, ditherThreshold(i.position().xy));
        float shown = visible * keep;

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, base.rgb, edge) : base.rgb;
        s.roughness = env::igcRoughness(L.roughnessUv(i));
        s.metal = sampleMap(metal, L.metalUv(i)).x;
        s.ao = sampleMap(ao, L.aoUv(i)).x;
        s.normal = env::igcNormal(L.normalUv(i));
        s.emission = emission * shown;
        s.coverage = visible;
        s.alpha = (lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep) * shown;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float noise = 0.0299999993 - ditherNoise(i.position().xy) * 0.119999997;
        float strength = saturate(max(mat(TranslucencyIntensity) * (noise + sampleMap(tex104, L.thicknessUv(i)).x),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = sampleMap(tex145, L.maskUv(i)).x > 0.5;
        return env::thinTranslucency(on, sampleMap(tex11, L.translucencyUv(i)).rgb * strength);
    }
};
