// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' dissolving surfaces (`prop_def_gbuff_basic_dissolve` and the physical
// translucency's): the props' standard surface, cut away by a dissolve that a map
// and a direction drive, with a glowing, coloured edge. A policy places the maps,
// sums the dissolve's sphere and colours the surface under the edge.

#include "prelude.slangh"
__include "graphs/env/prop/basic";

/// A dissolving prop's maps: the standard ones, the dissolve map's and (the
/// translucent one's) the translucency map's.
public struct DissolvePropUvs
{
    public env::Uvs maps;
    public float2 dissolve, translucency;

    /// The basic props': env::propUvs on TEXCOORD9-11 with the dissolve map where they
    /// put the dye's mask, which moves to 11.xy.
    public static DissolvePropUvs basic(Interpolants i)
    {
        DissolvePropUvs u;
        split(i.texcoord9(), u.maps.albedo, u.maps.aoSecond);
        split(i.texcoord10(), u.maps.aoThird, u.dissolve);
        split(i.texcoord11(), u.maps.dyeMask, u.maps.emissive);
        return u;
    }

    /// The translucent props': the translucency and the albedo on TEXCOORD9, the
    /// occlusion's sets on 10, the dissolve and the dye's mask on 11, the emissive on 12.xy.
    public static DissolvePropUvs translucent(Interpolants i)
    {
        DissolvePropUvs u;
        split(i.texcoord9(), u.translucency, u.maps.albedo);
        split(i.texcoord10(), u.maps.aoSecond, u.maps.aoThird);
        split(i.texcoord11(), u.dissolve, u.maps.dyeMask);
        u.maps.emissive = i.texcoord12().xy;
        return u;
    }
}

/// What sets a dissolving prop apart from another.
public interface IPropDissolve
{
    static DissolvePropUvs uvs(Interpolants i);
    static env::Dissolve dissolve(Interpolants i, float2 mapUv);
    /// The colour under the dissolve's edge, from the albedo map's @p base.
    static float3 color(float4 base, env::Uvs maps, Interpolants i);
}

/// The props' standard surface under the dissolve; UseDissolveEdge lays a colour
/// (flat, or read along a gradient) and a glow on the band the dissolve is about
/// to take.
public struct EnvPropDissolveOf<P : IPropDissolve> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        DissolvePropUvs uv = P.uvs(i);
        env::Dissolve d = P.dissolve(i, uv.dissolve);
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

        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.emission = emission;
        s.coverage = 1.0;
        s.alpha = keep * keep * lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * ditherVisible(i, threshold);
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// The basic props': the bounds' dissolve on TEXCOORD9-11, the props' colour.
public struct PropDissolveBasic : IPropDissolve
{
    public static DissolvePropUvs uvs(Interpolants i) { return DissolvePropUvs.basic(i); }
    public static env::Dissolve dissolve(Interpolants i, float2 mapUv) { return env::dissolve(i, mapUv); }
    public static float3 color(float4 base, env::Uvs maps, Interpolants i) { return env::propAlbedo(base, maps.dyeMask, i); }
};

public typealias EnvPropDissolve = EnvPropDissolveOf<PropDissolveBasic>;
