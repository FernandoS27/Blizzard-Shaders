// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the vertex halves of the actors' colour passes pass before their pairs, over the policies
// of graphs/vertex/vfx/actor_unique.slang and actor_forward.slang: the spirit realm's, the ruler
// pet's, the zeal afterimage's and the mirage's.

#include "prelude.slangh"
__include "graphs/vertex/vfx/actor_unique";

/// S's raw values, the object-space point (TEXCOORD7) and uv0 (TEXCOORD8).
public struct VfxActorPositionUv0Raw<S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxActorPositionRaw<S>.raw(v, o);
        o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
    }
};

/// The ruler pet's: R's raw values, then at TEXCOORD kAt S's alpha fresnel (x), 1 where the
/// vertex stands above Height Cutoff in the bounds' height (y), and its emissive fresnel (z).
public struct VfxActorHeightFresnelRaw<R : IWindNoiseRaw, S : IVfxActorSpace, let kAt : int> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float3 position = S.position(v);
        float2 fresnel = VfxFresnelAlphaEmissive.value(vfxVertexFacing(S.world(v), position, S.normal(v))).xy;
        float reach = (actor::boundsMax().z - actor::boundsMin().z) * 0.5;
        float above = ceil(((position.z / reach) * 0.5 + 0.5) - mat(HeightCutoff));
        o.setTexcoord(kAt, float4(fresnel.x, above, fresnel.y, 0.0));
    }
};

/// The zeal afterimage's inner glow: how sharply it falls from the normals facing the camera.
static const float kInnerGlowPower = 11.0;

/// The zeal afterimage's: at TEXCOORD7 the glow inside the body, a ring where S's normal turns a
/// little off the camera's axis.
public struct VfxActorInnerGlowRaw<S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        float3 worldNormal = mul((float3x3)S.world(v), S.normal(v));
        float toward = saturate(mul((float3x3)scene::view(), worldNormal).z);
        o.setTexcoord7(float4(saturate(powExp2(toward, kInnerGlowPower) * (1.0 - toward)), 0.0, 0.0, 0.0));
    }
};

/// The vertex pushed along its normal by Vertex Offset Multiplier.
public struct VfxVertexOffset : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        position = mat(VertexOffsetMultiplier) * normal + position;
    }
};

/// The mirage's light: how much its feet lose of it, by the height in the bounds.
static const float kMirageLift = 0.6;
/// How much later the sweep reaches a point, a unit away from the actor's origin.
static const float kMirageSweepDelay = 0.15;

/// `npc_mirage`'s: S's raw values and object-space point (TEXCOORD7), then at TEXCOORD10 its light's
/// lift (x), how far the actor's sweep has come over S's vertex (y) and the height in the bounds (z).
public struct VfxMirageRaw<S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxActorPositionRaw<S>.raw(v, o);
        float height = saturate(actor::boundsAt(v.position(), 2));
        float swept = saturate(appearance::frozenSwipe() - length(S.position(v)) * kMirageSweepDelay);
        o.setTexcoord10(float4(height * kMirageLift - kMirageLift, swept, height, 0.0));
    }
};
