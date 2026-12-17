// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' dissolving subsurface props (`IGC_LSC_lilith_shieldwingdissolve_...`,
// `IGC_LSC_1070_daggerformation_...`): EnvIgc's surface and translucency, cut away by the
// props' dissolve (graphs/env/prop/translucency_dissolve.slang) with its coloured, glowing edge.

#include "prelude.slangh"
__include "graphs/env/igc/igc";
__include "graphs/env/prop/translucency_dissolve";

/// Which UV set each map reads, and the emissive map's glow.
public interface IIgcDissolveLayout
{
    static IgcUvs uvs(Interpolants i);
    static float glow(IgcUvs uv);
}

/// The shield wing: the emissive map scaled by EmissiveMultiplier.
public struct IgcDissolveShieldWing : IIgcDissolveLayout
{
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.dissolveShieldWing(i); }
    public static float glow(IgcUvs uv) { return sampleMap(emissiveMaskMap, uv.emissive).x * mat(EmissiveMultiplier); }
};

/// The dagger formation: the emissive map as it is, on the set ZSwitchUVsetsEmissive picks.
public struct IgcDissolveDaggers : IIgcDissolveLayout
{
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.dissolveDaggers(i); }
    public static float glow(IgcUvs uv) { return sampleMap(emissiveMaskMap, uv.switchedEmissive()).x; }
};

/// The dissolve keeps a pixel twice over: once in its alpha, and again, with the vertex
/// fade's dither, in both its alpha and its glow.
public struct EnvIgcDissolve<L : IIgcDissolveLayout> : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        IgcUvs uv = L.uvs(i);
        env::Dissolve d = env::dissolveCentred(i, uv.dissolve);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));
        bool edgeOn = matOn(UseDissolveEdge);
        float glow = L.glow(uv);
        float emission = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
        emission = matOn(ExposureCompensationEnabled) ? unexposed(emission) : emission;
        float4 base = sampleMap(albedo, uv.albedo);

        float3 edgeColor = env::dissolveEdgeColor(edge);
        float visible = ditherVisible(i, ditherThreshold(i.position().xy));
        float shown = visible * keep;

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, base.rgb, edge) : base.rgb;
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = env::igcNormal(uv.normal);
        s.emission = emission * shown;
        s.coverage = visible;
        s.alpha = (lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep) * shown;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i) { return env::igcTranslucency(i, L.uvs(i)); }
};
