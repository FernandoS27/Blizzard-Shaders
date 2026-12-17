// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' `_twoEmissive` surfaces: two emissive masks blended, and no emissive
// colour over the albedo.

#include "prelude.slangh"

/// Metal and albedo on 11, AO and the normal on 12, the detail sets on 13 and 14 (the
/// dye mask on 14's zw), the two emissive masks on 15; frost on 10's z.
public struct HeroTwoEmissiveLayout : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        uv.frostMask = i.texcoord10().z;
        split(i.texcoord11(), uv.maps.metal, uv.maps.albedo);
        split(i.texcoord12(), uv.maps.ao, uv.maps.normal);
        split(i.texcoord13(), uv.detail1, uv.detail2);
        split(i.texcoord14(), uv.detail3, uv.dyeMask);
        uv.emissiveMask = i.texcoord15().xy;
        uv.maps.emissive = i.texcoord15().zw;
        uv.maps.emissiveColor = i.texcoord15().zw;
        return uv;
    }
    public override static float2 emissiveMaskUv(float4 uv0, HeroUvs uv) { return uv.emissiveMask; }
};

/// The first mask (emissiveMaskMap) and the second (tex202, on the emissive map's UV), each by
/// its multiplier, added or, in blend mode 1, multiplied. Inlined, so the surface's
/// unused emissive map (tex201) leaves no binding behind (WGSL refuses the clash).
public struct HeroEmissiveTwo : IHeroEmissive
{
    [ForceInline] public static float inverse() { return 0.0; }
    [ForceInline] public static float3 color(float2 uv, float4 obj, Interpolants i) { return float3(0.0, 0.0, 0.0); }
    [ForceInline] public static float term(float mask, float emMap, float2 emissiveUv)
    {
        float first = mat(EmissiveMultiplier) * mask;
        float second = sampleMap(actor::emissive2Map, emissiveUv).x * mat(EmissiveMultiplier2);
        return mat(EmissiveBlendMode) == MaskBlend.Multiply ? first * second : first + second;
    }
    [ForceInline] public static float3 lay(float3 base, float3 emColor, float emLerp) { return base; }
};
