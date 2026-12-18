// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' dissolving soft surfaces (`prop_def_gsoft_basic_dissolve`): EnvPropDissolve's
// dissolve and edge over a soft surface whose alpha the pass tests and blends by.

#include "prelude.slangh"
__include "graphs/env/prop/dissolve";

/// What sets one dissolving soft prop apart from another: its maps and its colour.
public interface ISoftDissolve
{
    static DissolvePropUvs uvs(Interpolants i);
    /// The colour under the dissolve's edge, from the albedo map's @p base.
    static float3 color(float4 base, env::Uvs maps, Interpolants i);
}

/// The dissolve, its edge's colour and glow and the hit flash as EnvPropDissolve lays them;
/// kept where the vertex fade and the dissolve keep it. The alpha is the dissolve's keep
/// times the albedo's alpha (its share EnvColorTextureAlphaInfluence) times the soft edge,
/// dithered to 0 or 1 where EnableDitheredAlpha says.
public struct EnvSoftPropDissolveOf<P : ISoftDissolve> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        DissolvePropUvs uv = P.uvs(i);
        env::Dissolve d = env::dissolve(i, uv.dissolve);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardMaps(uv.maps, uv.maps.standard());

        bool edgeOn = matOn(UseDissolveEdge);
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));
        float glow = env::propGlow(uv.maps.emissive, threshold);
        float emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + glow : glow;
        emission = matOn(ExposureCompensationEnabled) ? unexposed(emission) : emission;

        float3 color = P.color(base, uv.maps, i);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        float alpha = lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep * env::softEdge(i);
        float dithered = alpha >= threshold ? 1.0 : 0.0;

        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.emission = emission;
        s.coverage = ditherVisible(i, threshold) * keep;
        s.alpha = lerp(alpha, dithered, mat(EnableDitheredAlpha));
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// The basic props': DissolvePropUvs.basic, the standard colour (no HSV shift).
public struct SoftDissolveBasic : ISoftDissolve
{
    public static DissolvePropUvs uvs(Interpolants i) { return DissolvePropUvs.basic(i); }
    public static float3 color(float4 base, env::Uvs maps, Interpolants i)
    {
        return env::softPlainAlbedo(env::dyedAlbedo(base.rgb, maps.dyeMask, i));
    }
};

public typealias EnvSoftPropDissolve = EnvSoftPropDissolveOf<SoftDissolveBasic>;
