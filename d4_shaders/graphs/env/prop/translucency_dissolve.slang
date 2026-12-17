// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_physicalTranslucency_dissolve`: EnvPropDissolve's surface on
// other UV sets, without the HSV shift, passing light through as the layered
// physical translucency does.

#include "prelude.slangh"
__include "graphs/env/prop/dissolve";

/// The translucent props' sets from TEXCOORD9, the dissolve map after the
/// occlusion's; its sphere summed from the centre; the colour world-dyed,
/// brightened and greyed by Helltide.
public struct PropDissolveTranslucent : IPropDissolve
{
    public static DissolvePropUvs uvs(Interpolants i) { return DissolvePropUvs.translucent(i); }
    public static env::Dissolve dissolve(Interpolants i, float2 mapUv) { return env::dissolveCentred(i, mapUv); }
    public static float3 color(float4 base, env::Uvs maps, Interpolants i)
    {
        float3 color = saturate(env::dyedAlbedo(base.rgb, maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        return helltideDesaturate(color);
    }
};

public struct EnvPropTranslucencyDissolve : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i) { return EnvPropDissolveOf<PropDissolveTranslucent>.evaluate(i); }

    /// Coloured by the albedo before the edge and the hit flash.
    public static float4 translucency(Surface s, Interpolants i)
    {
        typealias P = PropDissolveTranslucent;
        DissolvePropUvs uv = P.uvs(i);
        Surface plain = s;
        plain.albedo = P.color(sampleMap(albedo, uv.maps.albedo), uv.maps, i);
        return env::layered2Translucency(plain, uv.translucency);
    }
};
