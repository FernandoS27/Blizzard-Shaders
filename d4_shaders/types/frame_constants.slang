// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The frame passes' own constants. Each pass fills CBCommon, CBOther and CBLights its own
// way, so each accessor is named for its pass; CBStatic's rows, which every program shares,
// are in scene.

#include "prelude.slangh"

namespace diablo4::frame
{
// The sun (light_sun_ps_main).

/// CBCommon 0: the cascade's depth window, in from x over 1 / y, out from z over 1 / w.
[ForceInline] public float4 cascadeWindow() { return gCommon[0]; }
/// CBCommon 1's zw: the shadow map's texel size.
[ForceInline] public float2 shadowTexelSize() { return gCommon[1].zw; }
/// CBOther 1's y [inferred]: the map's depth range, negated, which skin's thickness is over.
[ForceInline] public float shadowDepthRange() { return gOther[1].y; }
/// CBOther 6..9: the cascade's map from view space.
[ForceInline] public float4x4 shadowFromView() { return float4x4(gOther[6], gOther[7], gOther[8], gOther[9]); }
/// CBLights 0..2: the sun's direction in view space (toward the scene), the sine of its
/// soft angular radius, and its colour (w the profiled surface's specular), as a directional
/// light at @p row lays them; the forward pass's lists lay theirs the same way.
[ForceInline] public float3 directionalLightDirection(int row) { return gLights[row].xyz; }
[ForceInline] public float directionalLightSinSoft(int row) { return gLights[row + 1].w; }
[ForceInline] public float4 directionalLightColor(int row) { return gLights[row + 2]; }
[ForceInline] public float3 sunDirection() { return directionalLightDirection(0); }
[ForceInline] public float sunSinAlphaSoft() { return directionalLightSinSoft(0); }
[ForceInline] public float4 sunColor() { return directionalLightColor(0); }

// The probes (ibl_ps).

/// CBOther 6..8's xyz: the view's rotation into the world, which the SH is stored in.
[ForceInline] public float3x3 viewRotationToWorld() { return float3x3(gOther[6].xyz, gOther[7].xyz, gOther[8].xyz); }
/// CBCommon 45..47: the probe's SH, a row per channel.
[ForceInline] public float4 shCoefficients(uint channel) { return gCommon[45 + channel]; }

// The local lights (light_ps).

/// CBLights 199..202, a point light: its position and 1 / radius, its colour and the
/// specular's scale, its shape (falloff bias, -, source radius, soft radius), and two
/// halves, the falloff exponent high and the profiled surface's specular low. The forward
/// pass lays its lists' point lights the same way from their rows.
[ForceInline] public float4 pointLightPlace(int row = 199) { return gLights[row]; }
[ForceInline] public float4 pointLightColor(int row = 199) { return gLights[row + 1]; }
[ForceInline] public float4 pointLightShape(int row = 199) { return gLights[row + 2]; }
[ForceInline] public uint pointLightHalves(int row = 199) { return asuint(gLights[row + 3].z); }
[ForceInline] public float pointLightExponent(int row = 199) { return f16tof32(pointLightHalves(row) >> 16); }
[ForceInline] public float pointLightProfiledSpecular(int row = 199) { return f16tof32(pointLightHalves(row) & 0xFFFFu); }
/// CBLights 383..388, a spot light: its position, axis and falloff bias, cone (1 / radius,
/// -, cos outer, cos inner), size (source radius, soft radius), falloff exponent (387.w's
/// low half) and colour; the forward pass's spots likewise from their rows.
[ForceInline] public float3 spotLightPosition(int row = 383) { return gLights[row].xyz; }
[ForceInline] public float4 spotLightAxis(int row = 383) { return gLights[row + 1]; }
[ForceInline] public float4 spotLightCone(int row = 383) { return gLights[row + 2]; }
[ForceInline] public float4 spotLightSize(int row = 383) { return gLights[row + 3]; }
[ForceInline] public float spotLightExponent(int row = 383) { return f16tof32(asuint(gLights[row + 4].w) & 0xFFFFu); }
[ForceInline] public float4 spotLightColor(int row = 383) { return gLights[row + 5]; }
/// A forward spot's row + 6: what an unshadowed spot casting no projected texture weighs its
/// colour by [inferred: by its read; writer not traced].
[ForceInline] public float4 spotLightTint(int row = 383) { return gLights[row + 6]; }
/// CBLights 698..701, a capsule light: its centre and 1 / radius, its axis and half its
/// length, its colour and its falloff's bias; the forward pass's dimming capsules likewise.
[ForceInline] public float4 capsuleLightCenter(int row = 698) { return gLights[row]; }
[ForceInline] public float4 capsuleLightAxis(int row = 698) { return gLights[row + 1]; }
[ForceInline] public float4 capsuleLightColor(int row = 698) { return gLights[row + 2]; }
[ForceInline] public float capsuleLightBias(int row = 698) { return gLights[row + 3].x; }
/// CBLights 743..746 and CBOther 6..8, the character light: CBOther 6..8 carry a view
/// position into the cylinder's frame (their w and 743 place it); its direction, its
/// colour, and its bounds (the radius's fade in xy, the height's in zw).
[ForceInline] public float3x3 characterLightFrame() { return float3x3(gOther[6].xyz, gOther[7].xyz, gOther[8].xyz); }
[ForceInline] public float3 characterLightFrameOffset() { return float3(gOther[6].w, gOther[7].w, gOther[8].w); }
[ForceInline] public float3 characterLightCenter() { return gLights[743].xyz; }
[ForceInline] public float3 characterLightDirection() { return gLights[744].xyz; }
[ForceInline] public float4 characterLightColor() { return gLights[745]; }
[ForceInline] public float4 characterLightBounds() { return gLights[746]; }

// The forward pass's lights (the lit particles and trails) [inferred from their reads; writer
// not traced]. Each list lays light i at its row (forward*Row) as the deferred light of its
// kind above; a shadowed light's shadow rows follow by its index k among the shadowed ones. A
// dimming light (one that takes light away) carries its strength (x) and power (w) where its
// kind's colour is.

/// CBLights 738..742: how many lights of each list the pass holds; the sphere lights are the
/// first of their list.
public struct ForwardLightCounts
{
    /// The sun (0 or 1), directional lights, shadowed directional ones (2 at most).
    public int sun, directional, shadowedDirectional;
    /// Point lights and the sphere ones among them, shadowed ones (4 at most) and the sphere
    /// ones among those, dimming ones (4 at most).
    public int point, spherePoint, shadowedPoint, shadowedSpherePoint, dimmingPoint;
    /// Spot lights and the sphere ones, shadowed ones (4 at most) and the sphere ones among
    /// those, the dimming one (0 or 1).
    public int spot, sphereSpot, shadowedSpot, shadowedSphereSpot, dimmingSpot;
    /// The capsule (0 or 1), dimming capsules (4 at most), local reflection probes (2 at most).
    public int capsule, dimmingCapsule, localProbes;
};

[ForceInline] public ForwardLightCounts forwardLightCounts()
{
    int4 r738 = asint(gLights[738]), r739 = asint(gLights[739]), r740 = asint(gLights[740]), r741 = asint(gLights[741]);
    ForwardLightCounts n;
    n.sun = r738.x;
    n.directional = r738.y;
    n.shadowedDirectional = r738.z;
    n.point = r738.w;
    n.dimmingPoint = r739.x;
    n.shadowedPoint = r739.y;
    n.shadowedSpherePoint = r739.z;
    n.spot = r739.w;
    n.dimmingSpot = r740.x;
    n.shadowedSpot = r740.y;
    n.capsule = r740.z;
    n.dimmingCapsule = r740.w;
    n.spherePoint = r741.x;
    n.sphereSpot = r741.z;
    n.shadowedSphereSpot = r741.w;
    n.localProbes = asint(gLights[742].x);
    return n;
}

/// CBLights 741.y: how many projected textures (pass 136..139) the pass holds, the shadowed
/// spots' first [inferred: by its reads; writer not traced].
[ForceInline] public int forwardSpotCookieCount() { return asint(gLights[741].y); }

/// The row each list lays its light @p i at.
public static const int kForwardSunRow = 160;
[ForceInline] public int forwardDirectionalRow(int i) { return 5 * i; }
[ForceInline] public int forwardShadowedDirectionalRow(int k) { return 179 + 5 * k; }
[ForceInline] public int forwardPointRow(int i) { return 199 + 4 * i; }
[ForceInline] public int forwardDimmingPointRow(int i) { return 327 + 4 * i; }
[ForceInline] public int forwardShadowedPointRow(int k) { return 343 + 4 * k; }
[ForceInline] public int forwardSpotRow(int i) { return 383 + 7 * i; }
public static const int kForwardDimmingSpotRow = 607;
[ForceInline] public int forwardShadowedSpotRow(int k) { return 614 + 7 * k; }
[ForceInline] public int forwardDimmingCapsuleRow(int i) { return 702 + 4 * i; }

/// A directional light's region, at its row's 3 and 4: a world point (xyz) and where the fade
/// starts (w, below 0 none); the region's half size (xy; a sphere of radius x where y is below
/// 0) and where the fade ends (w).
[ForceInline] public float4 directionalLightRegion(int row) { return gLights[row + 3]; }
[ForceInline] public float4 directionalLightRegionSize(int row) { return gLights[row + 4]; }

/// A shadowed point light at @p row: one less its shadow's strength (its shape's y), and two
/// halves (y), the distance the shadow fades out from (low) and one over how far (high).
[ForceInline] public float pointLightShadowKeep(int row) { return gLights[row + 2].y; }
[ForceInline] public uint pointLightShadowFade(int row) { return asuint(gLights[row + 3].y); }
/// A shadowed spot light at @p row: one less its shadow's strength (its position's w), its
/// projected texture (pass texture 136 + k, -1 none), two halves, the map depth its shadow
/// fades out from (low) and one over how far (high), and its map's offset and scale (halves,
/// u low and v high).
[ForceInline] public float spotLightShadowKeep(int row) { return gLights[row].w; }
[ForceInline] public int spotLightCookie(int row) { return asint(gLights[row + 2].y); }
[ForceInline] public uint spotLightShadowFade(int row) { return asuint(gLights[row + 3].w); }
[ForceInline] public uint spotLightShadowOffsets(int row) { return asuint(gLights[row + 4].y); }
[ForceInline] public uint spotLightShadowScales(int row) { return asuint(gLights[row + 4].z); }

/// CBLights 165..178: the sun's cascade @p k's map from the world (k < 2); its depth window
/// (k < 3), whole from x on over 1 / y and out from z on over 1 / w; the maps' texel size.
[ForceInline] public float4x4 sunCascadeFromWorld(int k)
{
    return float4x4(gLights[165 + 4 * k], gLights[166 + 4 * k], gLights[167 + 4 * k], gLights[168 + 4 * k]);
}
[ForceInline] public float4 sunCascadeWindow(int k) { return gLights[173 + k]; }
[ForceInline] public float2 sunCascadeTexelSize() { return gLights[178].zw; }
/// CBLights 189..198: shadowed directional light @p k's map from the world, and the maps'
/// texel size.
[ForceInline] public float4x4 directionalShadowFromWorld(int k)
{
    return float4x4(gLights[189 + 4 * k], gLights[190 + 4 * k], gLights[191 + 4 * k], gLights[192 + 4 * k]);
}
[ForceInline] public float2 directionalShadowTexelSize() { return gLights[198].zw; }
/// CBLights 359..382: shadowed point light @p k's cube frame from the view, its compare
/// depth's terms (y less x over the major axis), and how far its four taps spread (z).
[ForceInline] public float3x4 pointShadowFrame(int k)
{
    return float3x4(gLights[359 + 4 * k], gLights[360 + 4 * k], gLights[361 + 4 * k]);
}
[ForceInline] public float4 pointShadowDepth(int k) { return gLights[375 + k]; }
[ForceInline] public float pointShadowSpread(int k) { return gLights[379 + k].z; }
/// CBLights 642..685: shadowed spot @p k's map from the view and its texel size; its
/// projected texture's frame from the world (three rows, the third its w), and the
/// texture's u and v from that frame's 0..1 square.
[ForceInline] public float4x4 spotShadowFromView(int k)
{
    return float4x4(gLights[642 + 4 * k], gLights[643 + 4 * k], gLights[644 + 4 * k], gLights[645 + 4 * k]);
}
[ForceInline] public float2 spotShadowTexelSize(int k) { return gLights[662 + k].zw; }
[ForceInline] public float3x4 spotCookieFromWorld(int k)
{
    return float3x4(gLights[666 + 4 * k], gLights[667 + 4 * k], gLights[669 + 4 * k]);
}
[ForceInline] public float4 spotCookieU(int k) { return gLights[682 + 4 * k]; }
[ForceInline] public float4 spotCookieV(int k) { return gLights[683 + 4 * k]; }
/// CBLights 718 + 10j: local reflection probe @p j (its cube pass texture 146 + j): three rows
/// from the view into its box; its centre (xyz) and the share of its radius it is whole within
/// (w); its radius or half size (xyz) and how far its reflections are parallax-corrected (w);
/// its shape (0 a sphere).
[ForceInline] public float3x4 localProbeFromView(int j)
{
    return float3x4(gLights[718 + 10 * j], gLights[719 + 10 * j], gLights[720 + 10 * j]);
}
[ForceInline] public float4 localProbeCentre(int j) { return gLights[722 + 10 * j]; }
[ForceInline] public float4 localProbeExtent(int j) { return gLights[723 + 10 * j]; }
[ForceInline] public int localProbeShape(int j) { return asint(gLights[724 + 10 * j].x); }

// The display map (display_map_ps).

/// CBCommon 45..47: the chromatic aberration's weights for the scene and its half and
/// full taps (xyz), its strength (45.w) and the falloff's start (46.w).
[ForceInline] public float3 aberrationWeights(uint tap) { return gCommon[45 + tap].xyz; }
[ForceInline] public float aberration() { return gCommon[45].w; }
[ForceInline] public float aberrationFalloffStart() { return gCommon[46].w; }
/// CBCommon 1: how much of itself the scene keeps under its bloom (z), and the dither's
/// amount in 255ths (w).
[ForceInline] public float bloomPreserve() { return gCommon[1].z; }
[ForceInline] public float ditherAmount() { return gCommon[1].w; }
/// CBOther 1..3: the white level (1.w) and the vignette: its centre (2.xy), scale (2.z)
/// by the aspect (1.yz), power (2.w) and colour (3.xyz).
[ForceInline] public float whiteLevel() { return gOther[1].w; }
[ForceInline] public float2 vignetteCenter() { return gOther[2].xy; }
[ForceInline] public float vignetteScale() { return gOther[2].z; }
[ForceInline] public float2 vignetteAspect() { return gOther[1].yz; }
[ForceInline] public float vignettePower() { return gOther[2].w; }
[ForceInline] public float3 vignetteColor() { return gOther[3].xyz; }

// The distortion's copy and the object motion blur (distortion_ps, motion_blur_ps).

/// CBCommon 0..1: what the copy adds to its triangle's four uvs, two a row.
[ForceInline] public float2 screenUvOffset(uint uv)
{
    float4 pair = gCommon[uv / 2];
    return uv % 2 == 0 ? pair.xy : pair.zw;
}
/// CBCommon 0: one step along the axis the dilate spreads (xy).
[ForceInline] public float2 dilateAxis() { return gCommon[0].xy; }
/// CBCommon 0's x: the part of a second a surface's motion smears over.
[ForceInline] public float shutter() { return gCommon[0].x; }

// The colour table (build_clut).

/// CBOther 0's z: how far the grade goes from one look to the other.
[ForceInline] public float gradeBlend() { return gOther[0].z; }
/// CBOther 18..20: the colour blindness's simulation; CBCommon 1.w its strength.
[ForceInline] public float3x4 colorBlindSimulation() { return float3x4(gOther[18], gOther[19], gOther[20]); }
[ForceInline] public float colorBlindStrength() { return gCommon[1].w; }
/// CBCommon 1: the tone curve's knee (x) and hue preservation (y), and the brightness (z).
[ForceInline] public float toneKnee() { return gCommon[1].x; }
[ForceInline] public float toneHuePreserve() { return gCommon[1].y; }
[ForceInline] public float clutBrightness() { return gCommon[1].z; }
/// CBCommon 0's w [inferred]: the display's gamma is 2 less it.
[ForceInline] public float gammaOffset() { return gCommon[0].w; }
/// CBCommon 79's x: the slice the engine draws, its own row, which the game's program
/// leaves unread.
[ForceInline] public uint clutSlice() { return uint(gCommon[79].x); }
} // namespace diablo4::frame
