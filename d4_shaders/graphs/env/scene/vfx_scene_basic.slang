// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_scene_def_gbuff_basic`: the sub-normalized props' surface tinted by
// ColorTint. Its permutation with the emissive maps glows by two masks
// (tex12, tex19) and a third (emissiveMaskMap), and moves the sets around them.

#include "prelude.slangh"
__include "graphs/env/prop/va_sub";

/// Without the emissive maps: EnvPropVaSub's sets.
public struct EnvVfxSceneBasic : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvPropVaSub.evaluate(i);
        s.albedo = s.albedo * mat(ColorTint).xyz;
        return s;
    }
};

/// The emissive VFX scenes' sets: the scenes' own on TEXCOORD7-9, the glow's masks and
/// the emissive map on 10, the second mask and the dye's mask on 11, the roughness on 12.
struct VfxEmissiveUvs
{
    env::OwnUvs own;
    float2 mask, secondMask;

    __init(Interpolants i)
    {
        own = env::sceneOwnUvs(i.texcoord7(), i.texcoord8(), i.texcoord9());
        split(i.texcoord10(), mask, own.maps.emissive);
        split(i.texcoord11(), secondMask, own.maps.dyeMask);
        own.roughness = i.texcoord12().xy;
    }
};

public struct EnvVfxSceneEmissive : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VfxEmissiveUvs uv = VfxEmissiveUvs(i);
        Surface s = env::vaSubSurface(i, uv.own);
        float mask = saturate(sampleMap(env::emissiveMask2Map, uv.secondMask).x * 2.0 * sampleMap(env::glowMaskMap, uv.mask).x);
        s.albedo = s.albedo * mat(ColorTint).xyz;
        s.emission = mask * mat(EnvEmissiveMultiplier) * sampleMap(emissiveMaskMap, uv.own.maps.emissive).x;
        return s;
    }
};
