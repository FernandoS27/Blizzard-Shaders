// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC blood's static water and its glob (V5 round 4, layer 18): the `_ws_vertex_noise`
// graph's bloat and push by a value noise drifting through the world or the object
// (VertexWsNoise's), on the instance stream and on objects that read the object through the whole
// of objectFromWorld; elsewhere the wind noise. And the ancient's raw halves.

#include "prelude.slangh"

/// Where the value noise reads the vertex: in the world, and in the object (offset by a seed).
public interface IWsNoiseSpace
{
    static float3 world(VertexIn v, float3 position);
    static float3 local(VertexIn v, float3 position);
}

/// The instance's world rows (TEXCOORD5..7); the object through its normal rows (13..15) on the
/// world's turn alone, offset by the instance's TEXCOORD16.w [inferred: its seed].
public struct WsNoiseInstance : IWsNoiseSpace
{
    static float3 turned(VertexIn v, float3 position)
    {
        return mul(float3x3(v.texcoord5().xyz, v.texcoord6().xyz, v.texcoord7().xyz), position);
    }

    public static float3 world(VertexIn v, float3 position)
    {
        return turned(v, position) + float3(v.texcoord5().w, v.texcoord6().w, v.texcoord7().w);
    }

    public static float3 local(VertexIn v, float3 position)
    {
        return WindNoiseInstanceSpace.toObject(v, turned(v, position)) + v.texcoord16().w;
    }
};

/// The draw's world rows; the object from the world position through objectFromWorld, its
/// translation and the actor's seed summed first.
public struct WsNoiseObject : IWsNoiseSpace
{
    public static float3 world(VertexIn v, float3 position)
    {
        float3x4 rows = draw::world();
        return mul(float3x3(rows[0].xyz, rows[1].xyz, rows[2].xyz), position) + float3(rows[0].w, rows[1].w, rows[2].w);
    }

    public static float3 local(VertexIn v, float3 position)
    {
        float3x4 toObject = draw::objectFromWorld();
        float seed = actor::animSeed();
        return float3(toObject[0].w + seed, toObject[1].w + seed, toObject[2].w + seed) +
               mul(draw::objectFromWorldRotation(), world(v, position));
    }
};

/// VertexWsNoise in space S: where IGC_Use_Positional_Offset_Noise is set, a bloat along the
/// normal and a push by three octaves of the drifting value noise; else A's step.
public struct VertexWsNoiseAt<S : IWsNoiseSpace, A : vertex::IAnim> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 drift = mat(Speed) * float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float3 noiseAt = (matOn(EnvStaticUseLocalPosition) ? S.local(v, position) : S.world(v, position)) * mat(NoiseScale) +
                         drift * scene::time();
        float3 noise = float3(vertex::valueNoise(noiseAt), vertex::valueNoise(noiseAt * mat(NoiseScaleMultiplierY)),
                              vertex::valueNoise(noiseAt * mat(NoiseScaleMultiplierZ)));
        float bloat = mat(VertexBloatAmount);
        float weight = vertex::kInstanceNoiseWeight;
        float amount = (bloat * dot(noise, float3(weight, weight, weight)) - bloat) * mat(NoiseBloatInfluence) + bloat;
        float3 pushed = (normal * amount + position) + mat(VertexOffsetStrength) * toSigned(noise);
        float3 blown = position;
        A.displace(v, last, blown, normal);
        position = matOn(IGCUsePositionalOffsetNoise) ? pushed : blown;
    }
};

/// `vfx_actor_unique_ancient_gsoft`'s raw halves: the stream's object-space point at TEXCOORD7,
/// uv0 at 8 and uv1 at 9.
public struct WaterPositionUv01Raw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(v.position());
        o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord9(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};
