// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the unique effect actors share (V5 round 3, fork U): the player proximity barriers
// (graphs/vfx/actor_barrier.slang), the rogue's shadow clones (graphs/vfx/actor_clone.slang), the
// portals that glow where they meet the scene (graphs/vfx/actor_parallax_portal.slang,
// graphs/vfx/actor_portal.slang) and the instanced unique ubers (graphs/vfx/actor_blend_unique.slang).

#include "prelude.slangh"

/// The instanced effects' interpolants: their values, flat, and the mesh's first UV set.
public struct VfxFlatLayout
{
    [ForceInline] public static float3 values(Interpolants i) { return i.texcoord8().xyz; }
    [ForceInline] public static float2 uv0(Interpolants i) { return i.texcoord7().xy; }
};

/// An instanced effect: the values ride TEXCOORD8, flat; the rigid one's distortion; no dye.
public struct VfxActorFlatValues : IVfxActor
{
    public static float3 values(Interpolants i) { return VfxFlatLayout.values(i); }
    public static float2 distortion(float3 values, float2 mapValue) { return VfxActorVertex.distortion(values, mapValue); }
    public static float3 dye(float3 color) { return color; }
};

namespace diablo4::vfx
{
/// The edge's glow where a portal meets the scene: 2000 at the contact, gone 0.075 off it.
public static const float kEdgeGlow = 2000.0;
public static const float kEdgeFadeScale = asfloat(0x41555555u); // 1 / 0.075

/// The plain forward dissolve, 0..1: the vertex's @p amount doubled by Alpha Dissolve, less 1,
/// plus the map's @p value raised to Alpha Dissolve Power Max.
public float linearDissolve(float amount, float value)
{
    return saturate((amount * 2.0 * mat(AlphaDissolve) - 1.0) + saturate(powExp2(value, mat(AlphaDissolvePowerMax))));
}

/// Helltide's water colour darkened over the shape's alpha @p shaped.
public float3 darkenedSea(float shaped)
{
    float3 sea = scene::helltideWaterColor();
    return (sea * kWaterDarken) * shaped + sea;
}

/// vfxBlendColor before its emission: the hostile tint, the exposure's compensation, and
/// Helltide's water colour @p sea laid over it where wet.
public float3 wetColor(float3 recolored, float3 sea, float exposure)
{
    float3 albedo = vfxHostileTint(recolored);
    float3 color = matOn(ExposureCompensationEnabled) ? albedo / exposure : albedo;
    return matOn(RecolorForHelltideWater) ? (sea - color) * vfxWet() + color : color;
}

/// vfxBlendColor with the edge's glow over the depth gap @p gap added to the emission.
public float3 edgeLitColor(float3 recolored, float shaped, float glow, float exposure, float gap)
{
    float3 color = wetColor(recolored, darkenedSea(shaped), exposure);
    float emission = (glow * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
    float edge = (1.0 - saturate(gap * kEdgeFadeScale)) * kEdgeGlow;
    return (scene::emissionScale() * ((emission + 1.0) + edge)) * color + color;
}
} // namespace diablo4::vfx
