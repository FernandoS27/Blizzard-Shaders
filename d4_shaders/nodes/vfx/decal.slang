// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the effect decals share (V7). A decal is a box over the scene: each pixel under it is
// unprojected from the scene's depth into the box, whose xy its maps are laid across. The game
// draws the lit ones over the G-buffer and the unlit ones over the lit scene; both fade toward
// the box's ends and off the slopes that turn from it.

#include "prelude.slangh"

/// The frame a decal's box hands its pixels, in view space.
public struct VfxDecalLayout
{
    /// The way the box looks out of the surface, and its tangent with its hand (w).
    public static float3 outward(Interpolants i) { return i.texcoord0().xyz; }
    public static float4 tangent(Interpolants i) { return i.texcoord1(); }
};

/// The scene's pixel a decal draws on.
public struct DecalPixel
{
    /// In view space and in the world.
    public float3 viewPosition;
    public float3 world;
    /// Across the decal, 0..1 (held to it), and along the box, -1..1 from end to end.
    public float2 across;
    public float along;

    public __init(Interpolants i)
    {
        float2 screen = scene::screenFromPixel(i.position().xy);
        viewPosition = gbuffer::viewPositionFromDepth(screen, pass39.SampleLevel(passSampler4, screen, 0.0).x);
        float4 worldPoint = mul(scene::inverseView(), float4(viewPosition, 1.0));
        world = worldPoint.xyz;
        float4 box = mul(worldPoint, decal::boxFromWorld());
        across = saturate(box.xy / box.w * 0.5 + 0.5);
        along = box.z / box.w;
    }

    /// Where the map on UV set @p set reads: a map its shader gives no set reads its corner.
    [ForceInline]
    public float2 uv(int set) { return set < 0 ? float2(0.0, 0.0) : decal::uv(set, across); }
};

/// What a decal lays over the surface under it.
public struct DecalSurface
{
    public float3 albedo;
    public float roughness;
    /// RT2.y, packed (gbuffer::encodeMetal and its kin).
    public float metal;
    public float ao;
    /// View space, unit.
    public float3 normal;
    /// RT1.z's emission, before its log encode.
    public float emission;
    /// Before the box's fades: what the pass's alpha test compares.
    public float alpha;
};

namespace diablo4::decal
{
/// A decal fades out over the last tenth of its box, at both ends.
static const float kEndFadeStart = 0.9;
static const float kEndFadeScale = 10.0;
/// ... and off the slopes that turn from it: whole up to 75 degrees, gone at 90 (their cosines).
static const float kSlopeFadeNone = -4.371139e-08;
static const float kSlopeFadeScale = 3.8637025;
/// ... but only where the depth changes from pixel to pixel by a twentieth or more.
static const float kSlopeDepthScale = 20.0;

/// What the box's ends leave of the decal.
public float endFade(DecalPixel p) { return 1.0 - saturate((abs(p.along) - kEndFadeStart) * kEndFadeScale); }

/// What the slope under the decal leaves of it, against the decal's view-space @p normal.
public float slopeFade(DecalPixel p, float3 normal)
{
    float3 right = ddxCoarse(p.viewPosition), down = ddyCoarse(p.viewPosition);
    float3 face = normalize(cross(down, right));
    float steep = saturate((abs(down.z) + abs(right.z)) * kSlopeDepthScale);
    float facing = smoothCurve(saturate((dot(normal, face) - kSlopeFadeNone) * kSlopeFadeScale));
    return (1.0 - facing) * steep + facing;
}

/// The decal's own normal: the way its box looks out of the surface.
public float3 boxNormal(Interpolants i) { return normalize(VfxDecalLayout.outward(i)); }

/// Tangent-space @p normal in view space, through the box's frame.
public float3 viewNormal(Interpolants i, float3 normal)
{
    float3 outward = VfxDecalLayout.outward(i);
    float4 tangent = VfxDecalLayout.tangent(i);
    return normalize(mul(normal, float3x3(tangent.xyz, cross(outward, tangent.xyz) * tangent.w, outward)));
}

/// @p alpha held to the ground the navmesh covers, where Only Display On Navmesh Surfaces is on.
public float onNavmesh(DecalPixel p, float alpha)
{
    float navmesh = navmeshMap.Sample(passSampler1, scene::navmeshUv(p.world.xy)).x;
    return matOn(OnlyDisplayOnNavmeshSurfaces) ? navmesh * alpha : alpha;
}

/// The glow @p glow, masked by the alpha @p alpha by Mask Emissive By Alpha.
public float maskedGlow(float glow, float alpha) { return mat(MaskEmissiveByAlpha) * (saturate(alpha) * glow - glow) + glow; }

/// The decal's G-buffer, laid over the scene's by its alpha in every target: no motion of its
/// own. The normal's z is held off -1, where its encode has no answer.
static const float kNormalZLow = -0.99;
public D4GBuffer write(DecalSurface s, float alpha)
{
    D4GBuffer o;
    o.rt0 = float4(gbuffer::encodeNoVelocity().xyz, alpha);
    o.rt1 = float4(s.normal.xy / sqrt(max(s.normal.z, kNormalZLow) * 8.0 + 8.0) + 0.5, gbuffer::encodeEmission(s.emission), alpha);  // formula
    o.rt2 = float4(s.roughness, s.metal, s.ao, alpha);
    o.rt3 = float4(s.albedo, alpha);
    return o;
}
} // namespace diablo4::decal
