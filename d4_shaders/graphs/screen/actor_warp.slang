// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The actors the scene is seen bent through (the later distortion passes, fork B): the mounts'
// glass (pass 2), the mirage (pass 1) and the spirit realm's aberrated distortion (pass 1). Their
// colour is their earlier passes'. Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"
__include "graphs/actor/npc/mirage";
__include "graphs/screen/legacy_masked";

namespace diablo4::glass
{
/// The glass's warp wraps half a turn of its map around the mount's bounds, and half of it down
/// them, rising a twentieth of their height a second.
static const float kWarpTurns = 0.07957747;  // formula: 0.5 / 2 pi
static const float kWarpHalfTurn = 0.25;
static const float kWarpRise = 0.05;
/// It bends the scene near the eye alone: gone at the fifth metre, by this power of the distance.
static const float kWarpNearness = 0.2;
static const float kWarpNearnessPower = 0.3;
/// How sharply it falls from the face on to the silhouette.
static const float kWarpFacingPower = 6.0;
} // namespace diablo4::glass

/// `mount_opaque_pbr_glass`: the wrapped normal map in the surface's tangent frame as the push,
/// laid over the scene by Screen Distortion 1 Strength where the glass is near and faces the eye.
public struct GlassWarp : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4x4 inverseView = scene::inverseView();
        float3 fromEye = (float3(inverseView[0].w, inverseView[1].w, inverseView[2].w) - scene::vfxEyePosition()) +
                         mul((float3x3)inverseView, i.viewPosition());
        float away = saturate(abs(powExp2(length(fromEye) * glass::kWarpNearness, glass::kWarpNearnessPower)));
        float facing = abs(dot(normalize(-i.viewPosition()), i.viewNormal()));

        float3 at = boundsUvw(ObjectLayout.objectPos(i).xyz);
        float2 uv = float2(atan2(toSigned(at.y), toSigned(at.x)) * glass::kWarpTurns + glass::kWarpHalfTurn,
                           ((scene::time() * glass::kWarpRise + 1.0) - at.z) * 0.5);
        float3 bend = unpackNormal(sampleMap(vfx::glassWarpMap, uv).xy);
        return float4(viewToTangent(bend, i), (((1.0 - away) * 2.0) * powExp2(facing, glass::kWarpFacingPower)) *
                                                  mat(ScreenDistortion1Strength));
    }
};

namespace diablo4::mirage
{
/// The mirage's bend is read from the middle half of its sphere map.
static const float kBendTiling = 0.25;
/// How sharply it goes to the silhouette, by Stealth Fresnel Intensity.
static const float kBendRimPower = 1.8;
} // namespace diablo4::mirage

/// `npc_mirage`: the sphere map's bend at the vertex normal as the push, whole face on and gone at
/// the silhouette, the sooner the farther from a tile's middle.
public struct MirageWarp : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 at = mirage::Wrap(ObjectLayout.objectPos(i)).at;
        float center = (abs(at.x - 0.5) + mirage::kCoreCenter) + abs(at.y - 0.5);
        float2 uv = i.viewNormal().xy * mirage::kBendTiling + mirage::kBendTiling;
        float2 bend = toSigned(sampleMap(vfx::mirageBendMap, uv).xy);
        float rim = 1.0 - abs(dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal())));
        float shown = saturate(1.0 - saturate(powExp2(rim, (mat(StealthFresnelIntensity) * mirage::kBendRimPower) * center)));
        return float4(shown * bend, 0.0, 1.0);
    }
};

/// `vfx_actor_blend_unique_unlit_spiritRealm_chromaticAberration_postDist_TEST`: the old actors'
/// two pushes (graphs/screen/legacy_masked.slang) by Post Distortion Global Strength besides.
public struct AberratedWarp : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 push = VfxLegacyPostDistortion.evaluate(i);
        return float4(push.xy * mat(PostDistortionGlobalStrength), push.zw);
    }
};
