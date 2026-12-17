// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' fuzzy cloth (`mount_opaque_cloth_fuzzy` and its alpha test): the mount's
// surface with the cloth's sheen, its anisotropy along a flow map.

#include "prelude.slangh"
__include "graphs/actor/mount/mount";

/// The cloth's sheen where the cloth mask and the metal leave it.
public struct HeroFinishFuzz : IHeroFinish
{
    public static void finish(inout actor::Surface s, float3 overlaid, HeroFinishIn inputs, Interpolants i)
    {
        float3 fuzzy = actor::clothFuzz(overlaid, normalize(-i.viewPosition()), inputs.unitViewNormal,
                                        mat(FuzzyShadingEffect),
                                   mat(FuzzyShadingPower));
        s.albedo = lerp(fuzzy, overlaid,
                        saturate((s.metal + 1.0) - sampleMap(actor::clothMaskMap, actor::PixelLayout.uv0(i).xy).x));
    }
};

/// The emissive map in TEXCOORD16's zw, its colour map in 17's xy.
public struct MountEmissiveUvs16zw : IMountEmissiveUvs
{
    public static float4 uvs(Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
};

struct MountClothFuzzyUvs
{
    float2 flow;
    [ForceInline] __init(Interpolants i) { flow = i.texcoord16().xy; }
};

/// The flow map in TEXCOORD16's xy, at the material's strength.
public struct MountClothFuzzy<O : IMountOpacity> : actor::IAnisoGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        return MountSurface<O, MountLayout<MountEmissiveUvs16zw>, HeroFinishFuzz>.evaluate(i);
    }
    public static float3 flow(Interpolants i)
    {
        MountClothFuzzyUvs uv = MountClothFuzzyUvs(i);
        return float3(toSigned(sampleMap(flowMap, uv.flow).xy), mat(AnisoFlowMapStrength));
    }
};
