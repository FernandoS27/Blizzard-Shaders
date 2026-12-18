// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of the remaining VFX actors' forward forms (V5 round 3, fork V4): the
// opaque unlit ubers' last clip position, the polar dissolve's and the bubbles' raw values,
// the proximity bubble's fresnel, the forms that pass uv2 beside their fresnel, the
// resurrection ghost's drift, the spawn pools' swell, the masked noise's push, the IGC
// flipbook atlas's step and the tornado's fades. The rest of these programs are
// graphs/vertex/vfx/actor_forward.slang's and actor_unique.slang's.

#include "prelude.slangh"
__include "graphs/vertex/vfx/actor_forward";

namespace diablo4::vertex
{
/// The resurrection ghost's drift: its first read rises kGhostRiseRate a second over
/// kGhostRiseSpan times the depth below the top; the drift sways kGhostSwayBase across, and
/// kGhostSwayGrowth more a unit of the actor's sway.
static const float kGhostRiseRate = 0.3;
static const float kGhostRiseSpan = 3.0;
static const float kGhostSwayBase = 0.08;
static const float kGhostSwayGrowth = 0.04;
/// `vfx_maskedNoise_vertAnim`: the push along the normal, in thousandths of Offset.
static const float kMaskedNoisePushScale = 0.001;
/// The abyss lord's spawn pools: the swell's map scrolls kPoolScrollRate a unit of V, its U
/// tiled kPoolTiling times; it swells kPoolSwellBase, and kPoolSwellRise more toward V's top
/// (V to the kPoolRisePower); it pushes along the normal, its z by kPoolSinkScale of
/// (normal z - 1).
static const float kPoolScrollRate = 1.25;
static const float kPoolTiling = 2.0;
static const float kPoolRisePower = 8.0;
static const float kPoolSwellRise = 3.0;
static const float kPoolSwellBase = 1.5;
static const float kPoolSinkScale = 0.25;
/// `vfx_actor_tornado_projectile`'s side fade: from 1 where the normal faces the view across
/// to 0 where it faces kSideFadeReach / (Vertex Normal Fade Threshold + 1) of the way back.
static const float kSideFadeReach = 4.0;

/// The resurrection ghost's drift noise (texture 99), the masked noise's push (texture 14)
/// and the spawn pools' swell (texture 42).
public property Texture2D<float4> ghostRiseMap { get { return tex99; } }
public property Texture2D<float4> maskedNoiseMap { get { return tex14; } }
public property Texture2D<float4> poolSwellMap { get { return tex42; } }

/// The point @p position's height within the appearance's bounds, 0..1.
float boundsHeight(float3 position)
{
    float low = actor::boundsMin().z;
    return (position.z - low) / (actor::boundsMax().z - low);
}

/// vertex::flipbookStep (graphs/vertex/vfx/actor_forward.slang) held on the last frame by an
/// unsigned min, as particle::nextFrameUv's: the IGC flipbook atlas's.
float2 flipbookStepUnsigned()
{
    uint current = uint(floor(actor::flipbookFrame()));
    uint count = uint(round(draw::flipbookFrameCount()));
    float2 size = draw::flipbookFrameSize();
    uint columns = uint(1.0 / size.x);
    uint column = current % columns;
    uint row = current / columns;
    uint next = draw::flipbookLoops() > 0.5 ? (current + 1u) % count : min(current + 1u, count - 1u);
    return float2(float(int(next % columns - column)) * size.x, float(int(next / columns - row)) * size.y);
}
} // namespace diablo4::vertex

/// The instanced opaque ubers: R's raw values, then where the vertex stood last frame at
/// TEXCOORD4: the instance's last rows (TEXCOORD9..11) under last frame's view, and its
/// projection.
public struct VfxInstanceLastClipRaw<R : IWindNoiseRaw> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float3 p = v.position().xyz;
        float4x4 lastView = scene::prevView();
        float4 w0 = v.texcoord9(), w1 = v.texcoord10(), w2 = v.texcoord11();
        o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(vertex::composeRow(lastView[0], w0, w1, w2), p),
                                               vertex::applyRow(vertex::composeRow(lastView[1], w0, w1, w2), p),
                                               vertex::applyRow(vertex::composeRow(lastView[2], w0, w1, w2), p))));
    }
};

/// `_UV2PolarDissolve`: the instance's dissolve value (TEXCOORD17.z), uv1 at TEXCOORD7 and the
/// effect's values (TEXCOORD16) at 8.
public struct VfxInstanceUv1ValuesRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord3(float4(v.texcoord17().z, 0.0, 0.0, 0.0));
        o.setTexcoord7(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
    }
};

/// `vfx_actor_playerProximityBubbleBarrier`'s fresnel: its inverse's term (Fresnel Inverse
/// Power and Slope, a fresnel of its own) and the plain term inverted.
public struct VfxFresnelBubbleBarrier : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        float logFacing = log2(facing);
        return float4(saturate(exp2(logFacing * mat(FresnelInversePower)) * mat(FresnelInverseSlope)),
                      1.0 - saturate(exp2(logFacing * mat(FresnelPower)) * mat(FresnelSlope)), 0.0, 0.0);
    }
};

/// The mephisto bubble's veins: graphs/vertex/vfx/actor_blend_moved.slang's VfxActorRawListUvs
/// with uv2 beside the fresnel: R's raw values, kCount pairs from TEXCOORD kFirst as
/// vfxListPair reads kUv1At, kUv1Of and kShiftAt, then uv2 and F's first two lanes of S's
/// vertex in the interpolant after them.
public struct VfxActorUv2FresnelListUvs<S : IVfxActorSpace, R : IWindNoiseRaw, F : IVfxVertexFresnel, let kFirst : int,
                                        let kCount : int, let kUv1At : int, let kUv1Of : int, let kShiftAt : int>
    : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        R.raw(v, o);
        [unroll]
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? vertex::vfxListPair(v, j + 1, kUv1At, kUv1Of, kShiftAt) : float2(0.0, 0.0);
            o.setTexcoord(kFirst + j / 2, float4(vertex::vfxListPair(v, j, kUv1At, kUv1Of, kShiftAt), second));
        }
        float4 fresnel = F.value(vfxVertexFacing(S.world(v), S.position(v), S.normal(v)));
        o.setTexcoord(kFirst + (kCount + 1) / 2, float4(v.texcoord2().xy, fresnel.xy));
    }
};

/// `resurrect_playerGhost*`: the ghost drifts along its sway (World Z Offset up, the sway's
/// width growing with the actor's ghost sway) by two reads of the rise noise around it, one
/// rising with time, where Enable Vertex Animation is on.
public struct VfxResurrectGhostDrift : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float2 polar = vertex::ghostDriftPolar(v.position().xyz);
        float below = 1.0 - polar.y;
        float rise = scene::time() * vertex::kGhostRiseRate + below * vertex::kGhostRiseSpan;
        float noise = ((mat(VertAnimNoiseIntensity) * 2.0) *
                       vertex::ghostRiseMap.SampleLevel(d4Sampler0, float2(polar.x, rise), 0.0).x) *
                      vertex::ghostRiseMap.SampleLevel(d4Sampler0, float2(polar.x, below), 0.0).x;
        float side = actor::ghostSway() * vertex::kGhostSwayGrowth + vertex::kGhostSwayBase;
        float3 dir = mul(draw::objectFromWorldRotation(), float3(side, side, mat(WorldZOffsetVertexAnim)));
        if (matOn(EnableVertexAnimation))
            position = dir * noise + position;
    }
};

/// The spawn pools (`worldBoss_abyssLord_spawnPool_blackunder`, `_spawnCrack_goo`): the
/// vertex swells along its normal by the swell map scrolling up uv0 with the appearance's
/// clock, more toward V's top, sinking where the normal leans off up.
public struct VfxSpawnPoolSwell : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float2 uv = v.texcoord0().xy;
        float scroll = appearance::animTime() + uv.y * vertex::kPoolScrollRate;
        float rise = saturate(powExp2(uv.y, vertex::kPoolRisePower));
        float swell = vertex::poolSwellMap.SampleLevel(d4Sampler0, float2(uv.x * vertex::kPoolTiling, scroll), 0.0).x;
        float amount = (rise * vertex::kPoolSwellRise + vertex::kPoolSwellBase) * swell;
        position = float3(amount * normal.x + position.x, amount * normal.y + position.y,
                          ((normal.z - 1.0) * vertex::kPoolSinkScale) * amount + position.z);
    }
};

/// `vfx_maskedNoise_vertAnim`: the vertex pushed along its normal by Offset thousandths of the
/// masked noise at uv0's transform kPush.
public struct VfxMaskedNoisePush<let kPush : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float push = (mat(Offset) * vertex::kMaskedNoisePushScale) *
                     vertex::maskedNoiseMap.SampleLevel(d4Sampler0, uvTransform(kPush, v.texcoord0().xy), 0.0).x;
        position = normal * push + position;
    }
};

/// ObjectRestPose with the tangent and the bitangent's sign from the vertex colour
/// (`vfx_actor_tornado_projectile`, whose colour stream holds them).
public struct VfxRestPoseColorTangent<A : vertex::IAnim> : vertex::IObjectPose
{
    public static void pose(VertexIn v, out float3 position, out float3 normal) { ObjectRestPose<A>.pose(v, position, normal); }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix)
    {
        float4 packed = v.color0();
        return vertex::tangentOut(mul(normalMatrix, packed.xyz), packed.w);
    }

    public override static float3 lastPosition(VertexIn v, float3 position) { return ObjectRestPose<A>.lastPosition(v, position); }
};

/// `IGC_vfx_flipbookAtlas_mv_6d`: R's raw values, then the step to the next frame
/// (vertex::flipbookStepUnsigned) at TEXCOORD7.
public struct VfxFlipbookAtlasStepRaw<R : IWindNoiseRaw> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        o.setTexcoord7(vfxParticleHalfPair(vertex::flipbookStepUnsigned()));
    }
};

/// The resurrection ghost: R's raw values, then the stream point's height in the bounds
/// (vertex::boundsHeight) at TEXCOORD kAt.
public struct VfxBoundsHeightRaw<R : IWindNoiseRaw, let kAt : int> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        o.setTexcoord(kAt, float4(vertex::boundsHeight(v.position().xyz), 0.0, 0.0, 0.0));
    }
};

/// `vfx_actor_tornado_projectile`: R's raw values, then at TEXCOORD kAt the stream point's
/// depth from the bounds' top (x) and its side fade (y): the stream normal against the view's
/// forward, both flattened onto the object's xy, from 1 where they cross to 0 by
/// kSideFadeReach / (Vertex Normal Fade Threshold + 1) of the way to facing the same way.
public struct VfxTornadoFadeRaw<R : IWindNoiseRaw, let kAt : int> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float3 forward = mul((float3x3)scene::inverseView(), float3(0.0, 0.0, -1.0));
        float2 across = mul(draw::objectFromWorldRotation(), forward).xy;
        float3 viewFlat = normalize(float3(across, 0.0));
        float3 normalFlat = normalize(float3(v.normal().xy, 0.0));
        float facing = dot(viewFlat, normalFlat);
        float side = saturate(((facing + 1.0) * -vertex::kSideFadeReach) / (mat(VertexNormalFadeThreshold) + 1.0) +
                              vertex::kSideFadeReach);
        o.setTexcoord(kAt, float4(1.0 - vertex::boundsHeight(v.position().xyz), side, 0.0, 0.0));
    }
};
