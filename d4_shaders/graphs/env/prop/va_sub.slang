// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props whose vertices are animated from a sub-normalized bounding box
// (`_va_sub_normalized`): the world-dyed surface with its maps raw, no
// brightness, no glow. The anisotropic one also hands the root a flow map.

#include "prelude.slangh"

/// The sub-normalized props' maps on TEXCOORD7-10.
public struct VaSubLayout
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        return env::subUvs(i.texcoord7(), i.texcoord8(), i.texcoord9(), i.texcoord10());
    }
};

/// The anisotropic one's maps on TEXCOORD8-12, the flow's and its strength's on 11.
public struct VaSubAnisoLayout
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        env::OwnUvs u = env::sceneOwnUvs(i.texcoord8(), i.texcoord9(), i.texcoord10());
        split(i.texcoord12(), u.maps.dyeMask, u.roughness);
        return u;
    }
    public static float4 flow(Interpolants i) { return i.texcoord11(); }
};

/// `prop_def_gbuff_va_sub_normalized`.
public struct EnvPropVaSub : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::vaSubSurface(i, VaSubLayout.uvs(i)); }
};

/// `prop_def_gbuff_aniso_va_sub_normalized`: the flow map and the anisotropy's
/// strength on their own set.
public struct EnvPropAnisoVaSub : IAnisoGraph
{
    public static Surface evaluate(Interpolants i) { return env::vaSubSurface(i, VaSubAnisoLayout.uvs(i)); }
    public static float3 flow(Interpolants i)
    {
        float4 uv = VaSubAnisoLayout.flow(i);
        float2 flowDir = toSigned(sampleMap(flowMap, uv.xy).xy);
        return float3(flowDir, sampleMap(env::anisotropyMap, uv.zw).x);
    }
};
