// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The blood flow's layout and UVs, which the heroes', items' and mounts' blood flow graphs share.

#include "prelude.slangh"

/// The blood flow: its speed's scale, the noise's spread about its middle, the mask's
/// gain, and the facing's power on its normal (the water's too).
public static const float kBloodFlowSpeedScale = 0.01;
public static const float kBloodFlowNoiseSpread = 0.2;
public static const float kBloodFlowNoiseHalf = 0.1;
public static const float kBloodFlowMaskGain = 1.2;
public static const float kFlowFacingPower = 3.0;

namespace diablo4::actor
{
/// The blood layer's UV by ChrGlobalUVType: the first set (0), the second (2) or
/// around the bounds (1).
public float2 bloodLayerUv(float4 obj, float4 uv0)
{
    float type = mat(ChrGlobalUVType);
    if (type == LayerUv.First)
        return uv0.xy;
    if (type == LayerUv.Second)
        return uv0.zw;
    if (type == LayerUv.BoundsCylinder)
        return boundsCylinderUv(obj);
    return uv0.xy;
}

/// The blood normal's UV: its transform's linear part of @p uv, the offset added to the
/// distorted layer UV first.
public float2 bloodNormalUv(float2 uv, float2 layerUv)
{
    float4 row0 = gMatTex[D4_MATTEX_BLOOD_NORMAL], row1 = gMatTex[D4_MATTEX_BLOOD_NORMAL + 1];
    return float2((row0.w + layerUv.x) + mad(row0.y, uv.y, row0.x * uv.x),
                  (row1.w + layerUv.y) + mad(row1.y, uv.y, row1.x * uv.x));
}
} // namespace diablo4::actor

/// Where a blood flow variant's UV sets sit.
public interface IHeroBloodLayout
{
    /// Metal (xy) and albedo (zw); the normal (xy) and AO (zw).
    static float4 baseUvs(Interpolants i);
    static float4 normalAoUvs(Interpolants i);
    /// The detail sets 1 (xy) and 2 (zw); 3 (xy) and the dye mask (zw).
    static float4 detailUvs(Interpolants i);
    static float4 detailUvs2(Interpolants i);
    /// The emissive map (xy) and its colour map (zw).
    static float4 emissiveUvs(Interpolants i);
    static float2 iridescenceMaskUv(Interpolants i);
    static float2 emissiveMaskUv(float4 uv0);
    /// The blood normal's UV before its transform, scrolled by @p scroll.
    static float2 bloodNormalUv(float4 uv0, float scroll);
}

/// Metal on TEXCOORD12's zw, albedo on 13's xy, the normal and AO on 14's xy, the detail
/// sets on 14's zw, 15's xy and 16's xy (the dye mask on 15's zw), the emissive map on
/// 17's zw, its colour on 18's xy and the iridescence mask on 18's zw; the blood normal
/// scrolls between the two UV sets.
public struct HeroBloodLayoutPlain : IHeroBloodLayout
{
    public static float4 baseUvs(Interpolants i) { return float4(i.texcoord12().zw, i.texcoord13().xy); }
    public static float4 normalAoUvs(Interpolants i) { return float4(i.texcoord14().xy, i.texcoord14().xy); }
    public static float4 detailUvs(Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().xy); }
    public static float4 detailUvs2(Interpolants i) { return float4(i.texcoord16().xy, i.texcoord15().zw); }
    public static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord17().zw, i.texcoord18().xy); }
    public static float2 iridescenceMaskUv(Interpolants i) { return i.texcoord18().zw; }
    public static float2 emissiveMaskUv(float4 uv0) { return uv0.xy; }
    public static float2 bloodNormalUv(float4 uv0, float scroll)
    {
        return float2(mat(Normal5UVSet) * (uv0.z - uv0.x) + uv0.x, (scroll + uv0.y) + mat(Normal5UVSet) *
                      (uv0.w - uv0.y));
    }
};
