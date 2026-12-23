// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of the forward model surfaces outside the ubers (V5 round 3, fork V3): the
// ghosts and their drift, the transparent PBR and fresnel actors, the flipbook blends, the fog
// actors and a few singles. Each is VfxActorColorPairs over a colour, a raw policy
// (graphs/vertex/vfx/actor_unique.slang's, or this file's) and the pairs.

#include "prelude.slangh"
__include "graphs/vertex/vfx/actor_unique";
__include "graphs/vertex/vfx/particle";

namespace diablo4::vertex
{
/// The ghosts' drift: two reads of the noise around the actor, one rising at kGhostDriftEarlyRate
/// a second from kGhostDriftEarlyTop less the height (halved), weighted kGhostDriftEarlyWeight,
/// the other at kGhostDriftLateRate over kGhostDriftLateSpan of the depth from the top. The
/// drift sways kGhostDriftSway across in x and y.
static const float kGhostDriftEarlyTop = 1.5;
static const float kGhostDriftEarlyRate = 0.31;
static const float kGhostDriftLateRate = 0.175;
static const float kGhostDriftLateSpan = 0.25;
static const float kGhostDriftEarlyWeight = 0.4;
static const float kGhostDriftSway = 0.04;
/// The druid's spirit's drift: kSpiritDriftSway across, less kSpiritDriftSwayFade of its alpha;
/// it swells along its normal by kSpiritDriftSwell as it fades.
static const float kSpiritDriftSway = 0.08;
static const float kSpiritDriftSwayFade = 0.055;
static const float kSpiritDriftSwell = 0.15;
/// The golden ghost's hair: its sway's phase spreads kHairSwayPhaseSpread per unit of the map's
/// green and turns back kHairSwayPhaseShift per unit of its red; its rate is kHairSwayRateBase
/// plus half the green. The sway moves y and z by kHairSwayCross of x's.
static const float kHairSwayPhaseSpread = 6.28;
static const float kHairSwayPhaseShift = 5.0;
static const float kHairSwayRateBase = 2.5;
static const float kHairSwayCross = 0.25;
/// The mirage's value noise: the point scaled by kMirageNoiseScale; the vertex moves up to
/// kMirageReach, centred (less kMirageCentre).
static const float kMirageNoiseScale = 1.5;
static const float kMirageReach = 0.1;
static const float kMirageCentre = 0.05;
/// `X1_SpiritRealm`'s fresnel power.
static const float kSpiritRealmFresnelPower = 0.75;

/// The ghosts' drift noise (texture 98), the druid's spirit's (texture 97) and the golden
/// ghost's hair sway (texture 109, the world dye mask's slot: red its reach, green its phase).
public property Texture2D<float4> ghostNoiseMap { get { return tex98; } }
public property Texture2D<float4> spiritNoiseMap { get { return tex97; } }
public property Texture2D<float4> hairSwayMap { get { return worldDyeMask; } }

/// The drift's place around the actor: the turn about its up axis, 0..1, of the stream's
/// point @p position within the appearance's bounds (x), and its height within them (y).
float2 ghostDriftPolar(float3 position)
{
    float3 low = actor::boundsMin().xyz;
    float3 p = (position - low) / (actor::boundsMax().xyz - low);
    return float2(angleTurns(toSigned(p.y), toSigned(p.x)), p.z);
}

/// The drift noise of @p map at the turn @p turns: its early read, weighted, plus its late one.
float ghostDriftNoise(Texture2D<float4> map, SamplerState s, float turns, float early, float late)
{
    return saturate(map.SampleLevel(s, float2(turns, early), 0.0).x * kGhostDriftEarlyWeight +
                    map.SampleLevel(s, float2(turns, late), 0.0).x);
}

/// The flipbook actor's step from its frame's cell (actor::flipbookFrame's floor) to the next
/// frame's, in UV: draw::flipbookFrameSize a cell, wrapped past the last frame where the
/// flipbook loops, else held on it (a signed min, where particle::nextFrameUv's is unsigned).
float2 flipbookStep()
{
    uint current = uint(floor(actor::flipbookFrame()));
    uint count = uint(round(draw::flipbookFrameCount()));
    float2 size = draw::flipbookFrameSize();
    uint columns = uint(1.0 / size.x);
    uint column = current % columns;
    uint row = current / columns;
    uint next = draw::flipbookLoops() > 0.5 ? (current + 1u) % count : uint(min(int(current + 1u), int(count - 1u)));
    return float2(float(int(next % columns - column)) * size.x, float(int(next / columns - row)) * size.y);
}
} // namespace diablo4::vertex

/// What a form writes on COLOR0 before its raw values.
public interface IVfxActorColor
{
    static void tint(VertexIn v, inout Interpolants o);
}

/// Nothing: COLOR0 keeps the root's fade, or the program has none.
public struct VfxNoColor : IVfxActorColor
{
    public static void tint(VertexIn v, inout Interpolants o) {}
};

/// The vertex colour in linear (vfxSetColor).
public struct VfxVertexColor : IVfxActorColor
{
    public static void tint(VertexIn v, inout Interpolants o) { vfxSetColor(v, o); }
};

/// The second vertex colour (COLOR1) in linear, on COLOR0.
public struct VfxSecondVertexColor : IVfxActorColor
{
    public static void tint(VertexIn v, inout Interpolants o)
    {
        float4 second = v.color1();
        o.setColor0(float4(gammaDecode(second.xyz), second.w));
    }
};

/// No raw values.
public struct VfxNoRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o) {}
};

/// graphs/vertex/vfx/actor_unique.slang's VfxActorCodedPairs with C's colour in place of the
/// linear vertex colour, and up to 18 pairs: C's colour, R's raw values, then kCount pairs from
/// TEXCOORD kFirst. Pair j's code is the five bits at 5 * (j % 6) of kCodes0 (pairs 0..5),
/// kCodes6 or kCodes12: transform code >> 1, on uv1 where code & 1, else on uv0.
public struct VfxActorColorPairs<C : IVfxActorColor, R : IWindNoiseRaw, let kFirst : int, let kCount : int,
                                 let kCodes0 : int, let kCodes6 : int, let kCodes12 : int> : vertex::IGraph
{
    static float2 pair(VertexIn v, int j)
    {
        int code = ((j < 6 ? kCodes0 : j < 12 ? kCodes6 : kCodes12) >> (5 * (j % 6))) & 31;
        if ((code & 1) != 0)
            return uvTransform(code >> 1, v.texcoord1().xy);
        return uvTransform(code >> 1, v.texcoord0().xy);
    }

    public static void vertex(VertexIn v, inout Interpolants o)
    {
        C.tint(v, o);
        R.raw(v, o);
        // Unrolled, so a form with no uv1 pair reads no uv1.
        [unroll]
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? pair(v, j + 1) : float2(0.0, 0.0);
            o.setTexcoord(kFirst + j / 2, float4(pair(v, j), second));
        }
    }
};

/// Where the ghosts' drift reads its seed and turns its sway into the object.
public interface IVfxGhostFrame
{
    static float seed(VertexIn v);
    static float3 toObject(VertexIn v, float3 dir);
}

/// A drawn ghost: the actor's seed, the object from the world's turn.
public struct VfxGhostActorFrame : IVfxGhostFrame
{
    public static float seed(VertexIn v) { return actor::animSeed(); }
    public static float3 toObject(VertexIn v, float3 dir) { return mul(draw::objectFromWorldRotation(), dir); }
};

/// An instanced ghost (`scene_fwd_emis_ghost`): the instance's seed (TEXCOORD16.w) and its rows
/// (TEXCOORD13..15), the sway taken through them as a row.
public struct VfxGhostInstanceFrame : IVfxGhostFrame
{
    public static float seed(VertexIn v) { return v.texcoord16().w; }
    public static float3 toObject(VertexIn v, float3 dir)
    {
        return mul(dir, float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz));
    }
};

/// The ghosts (`monster_ghost*`, `item_ghost`, `mount_ghost*`, `scene_fwd_emis_ghost`): the vertex
/// drifts by the noise around the actor (vertex::ghostDriftNoise, texture 98 on the point
/// sampler), masked by Mask 1's red at uv0's transform kMask, along the sway (World Z Offset up),
/// times Enable Vertex Animation or, kOffsetStrength (`mount_ghost_armor`), Vertex Offset
/// Strength.
public struct VfxGhostDrift<F : IVfxGhostFrame, let kMask : int, let kOffsetStrength : bool> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float2 polar = vertex::ghostDriftPolar(v.position().xyz);
        float seed = F.seed(v);
        float early = (seed + (vertex::kGhostDriftEarlyTop - polar.y) * 0.5) + scene::time() * vertex::kGhostDriftEarlyRate;
        float late = (seed + (1.0 - polar.y) * vertex::kGhostDriftLateSpan) + scene::time() * vertex::kGhostDriftLateRate;
        float noise = vertex::ghostDriftNoise(vertex::ghostNoiseMap, d4Sampler1, polar.x, early, late);
        float mask = vertex::maskMap.SampleLevel(d4Sampler0, uvTransform(kMask, v.texcoord0().xy), 0.0).x;
        float3 dir = F.toObject(v, float3(vertex::kGhostDriftSway, vertex::kGhostDriftSway, mat(WorldZOffsetVertexAnim)));
        float strength = kOffsetStrength ? mat(VertexOffsetStrength) : mat(EnableVertexAnimation);
        position = (dir * (mask * noise)) * strength + position;
    }
};

/// `npc_druid_rep_spirit`: the ghosts' drift on texture 97, its early read with no seed at half
/// a turn a second; the vertex starts a sway back and drifts up to twice it, the sway narrowing
/// with the spirit's alpha [inferred], and swells along its normal as it fades.
public struct VfxSpiritDrift : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float2 polar = vertex::ghostDriftPolar(v.position().xyz);
        float early = (vertex::kGhostDriftEarlyTop - polar.y) + scene::time() * 0.5;
        float late = scene::time() * vertex::kGhostDriftLateRate + (1.0 - polar.y) * 0.5;
        float side = vertex::kSpiritDriftSway - actor::spiritAlpha() * vertex::kSpiritDriftSwayFade;
        float3 dir = mul(draw::objectFromWorldRotation(), float3(side, -side, mat(WorldZOffsetVertexAnim)));
        float noise = vertex::ghostDriftNoise(vertex::spiritNoiseMap, d4Sampler0, polar.x, early, late);
        position = ((position - dir) + (dir * 2.0) * noise) + (normal * vertex::kSpiritDriftSwell) * actor::spiritFade();
    }
};

/// `akarat_goldenGhost_hair`: the hair sways along its normal by the sine of its phase
/// (vertex::hairSwayMap at uv1's transform kSway), times the map's red and Vert Anim Intensity.
public struct VfxHairSway<let kSway : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 s = vertex::hairSwayMap.SampleLevel(d4Sampler0, uvTransform(kSway, v.texcoord1().xy), 0.0);
        float phase = (s.y * vertex::kHairSwayPhaseSpread - s.x * vertex::kHairSwayPhaseShift) +
                      (s.y * 0.5 + vertex::kHairSwayRateBase) * scene::time();
        float amount = (sin(phase) * s.x) * mat(VertAnimIntensity);
        position = float3(amount * normal.x + position.x, (normal.y * vertex::kHairSwayCross) * amount + position.y,
                          (normal.z * vertex::kHairSwayCross) * amount + position.z);
    }
};

/// `npc_mirage`: the vertex shimmers by a value noise of the seeded point drifting along kDrift
/// times the Env Dir a second: 2 the body, 1 its distortion (the later distortion passes, fork B),
/// which so wobbles apart from it.
public struct VfxMirageNoise<let kDrift : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 drift = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ)) * float(kDrift);
        float3 noiseAt = (position + actor::animSeed()) * vertex::kMirageNoiseScale + drift * scene::time();
        float shimmer = vertex::valueNoise(noiseAt) * vertex::kMirageReach;
        position = (position - vertex::kMirageCentre) + shimmer;
    }
};

/// The flipbook blends: R's raw values, then the step to the next frame (vertex::flipbookStep)
/// at TEXCOORD8's xy, its zw left unwritten.
public struct VfxFlipbookStepRaw<R : IWindNoiseRaw> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        o.setTexcoord8(vfxParticleHalfPair(vertex::flipbookStep()));
    }
};

/// R's raw values, then the stream's object-space normal at TEXCOORD kAt.
public struct VfxActorNormalAtRaw<R : IWindNoiseRaw, let kAt : int> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        o.setTexcoord(kAt, float4(v.normal().xyz, 0.0));
    }
};

/// graphs/vertex/vfx/actor_unique.slang's VfxActorLastClipRaw for an unskinned surface: R's raw
/// values, then where the stream's point stood last frame at TEXCOORD4, through last frame's
/// world view and projection.
public struct VfxRestLastClipRaw<R : IWindNoiseRaw> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float3 p = v.position().xyz;
        float4x4 lastWorldView = draw::prevWorldView();
        o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(lastWorldView[0], p), vertex::applyRow(lastWorldView[1], p),
                                               vertex::applyRow(lastWorldView[2], p))));
    }
};

/// `Obscurer`: the object's origin in view space at TEXCOORD7.
public struct VfxViewOriginRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        float3 origin = ObjectOrigin.origin(v);
        float4x4 toView = scene::view();
        o.setTexcoord7(float4(vertex::applyRow(toView[0], origin), vertex::applyRow(toView[1], origin),
                              vertex::applyRow(toView[2], origin), 0.0));
    }
};

/// `X1_SpiritRealm`'s fresnel: the facing to vertex::kSpiritRealmFresnelPower.
public struct VfxFresnelSpiritRealm : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(saturate(powExp2(facing, vertex::kSpiritRealmFresnelPower)), 0.0, 0.0, 0.0);
    }
};

/// `Weapon_firstKhazra_Shadow`'s fresnel: the facing (to the power 1) inverted.
public struct VfxFresnelShadow : IVfxVertexFresnel
{
    public static float4 value(float facing) { return float4(1.0 - saturate(powExp2(facing, 1.0)), 0.0, 0.0, 0.0); }
};
