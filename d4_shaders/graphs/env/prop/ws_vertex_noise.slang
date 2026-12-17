// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_ws_vertex_noise`: the props' world-dyed surface with
// the emissive map, its normal map's slope scaled by IGCNormalIntensity. The
// world-space noise moves the vertices only.

#include "prelude.slangh"

/// The albedo on TEXCOORD8, the occlusion's sets on TEXCOORD9.xy and 8.zw, the
/// dye's mask on TEXCOORD13.xy and the emissive map on TEXCOORD11.zw.
public struct WsNoiseLayout : IPropLayout
{
    public static env::Uvs uvs(Interpolants i)
    {
        env::Uvs u;
        split(i.texcoord8(), u.albedo, u.aoSecond);
        u.aoThird = i.texcoord9().xy;
        u.emissive = i.texcoord11().zw;
        u.dyeMask = i.texcoord13().xy;
        return u;
    }
};

public struct EnvPropWsVertexNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs uv = WsNoiseLayout.uvs(i);
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(uv, i, threshold);
        s.normal = float3(s.normal.xy * mat(IGCNormalIntensity), s.normal.z);
        s.emission = env::propGlow(uv.emissive, threshold);
        return s;
    }
};
