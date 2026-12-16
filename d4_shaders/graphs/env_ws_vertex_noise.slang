// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_ws_vertex_noise`: the props' world-dyed surface with
// the emissive map, its normal map's slope scaled by IGCNormalIntensity. The
// world-space noise moves the vertices only.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The albedo on TEXCOORD8, the occlusion's sets on TEXCOORD9.xy and 8.zw, the
/// dye's mask on TEXCOORD13.xy and the emissive map on TEXCOORD11.zw.
public struct PropSetsWsNoise : IPropSets
{
    static float4 set0(Interpolants i) { return i.texcoord8(); }
    static float4 set1(Interpolants i) { return float4(i.texcoord9().xy, i.texcoord13().xy); }
    static float4 set2(Interpolants i) { return float4(i.texcoord11().zw, 0.0, 0.0); }
};

public struct EnvPropWsVertexNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::dyedSurface<PropSetsWsNoise>(i, threshold);
        s.normal = float3(s.normal.xy * mat(IGCNormalIntensity), s.normal.z);
        s.emission = env::propGlow(PropSetsWsNoise.set2(i).xy, threshold);
        return s;
    }
};
