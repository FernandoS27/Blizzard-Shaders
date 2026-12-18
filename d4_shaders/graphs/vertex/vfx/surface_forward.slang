// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of the scene, prop and IGC surfaces that draw forward (V5 round 3, fork
// V5): the extruded glow's push, and the raw values and poses those programs pass that
// graphs/vertex/vfx/actor_forward.slang's VfxActorColorPairs does not. The rest of these
// programs are that file's, actor_unique.slang's and the G-buffer's vertex graphs.

#include "prelude.slangh"
__include "graphs/vertex/env/motion";
__include "graphs/vertex/env/scene_uvs";
__include "graphs/vertex/vfx/actor_forward";
__include "graphs/vertex/wind_noise";

namespace diablo4::vertex
{
/// uv0 stretched by the instance's scale, as graphs/vertex/env/scene_uvs.slang's
/// BasicUvScaleUvs stretches it: u by the scale along the tangent, v along the bitangent.
float2 instanceScaledUv0(VertexIn v)
{
    float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
    float3 scale = float3(sqrt(w0.x * w0.x + w1.x * w1.x + w2.x * w2.x), sqrt(w0.y * w0.y + w1.y * w1.y + w2.y * w2.y),
                          sqrt(w0.z * w0.z + w1.z * w1.z + w2.z * w2.z));
    float3 tangent = v.tangent().xyz;
    return v.texcoord0().xy * float2(dominantScale(tangent, scale), dominantScale(cross(v.normal().xyz, tangent), scale));
}

/// `bloodTransformation_hlsl`'s rise: Vertex Rotation X times this, from this base.
static const float kBloodRiseScale = 25.0;
static const float kBloodRiseBase = -16.0;
/// Its noise push, a share of the contrast factor.
static const float kBloodNoiseReach = 0.3;
/// The squash on the moved vertex.
static const float3 kBloodSquash = float3(0.5625, 0.5625, 0.75);

/// `lacuni_trapper_bola_hlsl`'s pieces: the x past which a piece is the right one, and how
/// far a right piece's pivot moves on (0.85 - 1, as the program rounds it).
static const float kBolaRightEdge = 1.5;
static const float kBolaRightShift = -0.149999976;
/// A left piece's turn per unit of x (1 / 1.39).
static const float kBolaSwingFalloff = 0.719424486;
/// Each row's fixed tilt, in radians as the program writes them: the top, bottom and middle.
static const float kBolaTiltTop = -0.2;
static const float kBolaTiltBottom = 33.3333333;
static const float kBolaTiltMiddle = 66.6666667;
/// Vertex Rotation X's turns to radians, as the program rounds the turn.
static const float kBolaTurn = 6.283;
/// The wobble's rate (per second) and reach, and the scale of the whole.
static const float kBolaWobbleRate = 5.0;
static const float kBolaWobble = 0.03;
static const float kBolaScale = 0.2;

/// The eyelids' blink: the second wave's rate against Speed's, and the scale that takes a wave
/// from -2..0.7 to 0..1 (1 / 2.7; smoothstep(-2, 0.7, wave) as the program folds it).
static const float kEyelidSecondRate = 0.3867;
static const float kEyelidBlinkScale = 0.370370358;

/// How far inside an eye's sphere @p distance sits: smoothstep(0, Sphere Mask Softness).
float eyelidMask(float distance)
{
    float m = saturate(distance / mat(SphereMaskSoftness));
    return (m * m) * (3.0 - m * 2.0); // formula: smoothstep's 3 - 2t
}

/// How far @p z sits above a band @p width either side of @p height: smoothstep(height - width,
/// height + width, z).
float heightBand(float z, float height, float width)
{
    float t = saturate(((width + z) - height) / (width * 2.0));
    return (t * t) * (3.0 - t * 2.0); // formula: smoothstep's 3 - 2t
}

/// The edit-mode gizmo's size near the camera, and what it grows by to whole far off (1 - 0.33,
/// as the program rounds it).
static const float kGizmoShrinkFloor = 0.33;
static const float kGizmoShrinkSpan = 0.669999957;
} // namespace diablo4::vertex

/// The uv0 a pair list's uv0 pairs transform.
public interface IVfxUv0
{
    static float2 uv0(VertexIn v);
}

/// The stream's uv0.
public struct Uv0Plain : IVfxUv0
{
    public static float2 uv0(VertexIn v) { return v.texcoord0().xy; }
};

/// `scene_fwd_trans_basic_uvscale`: uv0 stretched by the instance's scale.
public struct Uv0InstanceScaled : IVfxUv0
{
    public static float2 uv0(VertexIn v) { return vertex::instanceScaledUv0(v); }
};

/// VfxActorColorPairs with its uv0 pairs on U's uv0: C's colour, R's raw values, then kCount
/// pairs from TEXCOORD kFirst, coded as VfxActorColorPairs codes them.
public struct VfxUv0ColorPairs<U : IVfxUv0, C : IVfxActorColor, R : IWindNoiseRaw, let kFirst : int, let kCount : int,
                               let kCodes0 : int, let kCodes6 : int, let kCodes12 : int> : vertex::IGraph
{
    static float2 pair(VertexIn v, int j)
    {
        int code = ((j < 6 ? kCodes0 : j < 12 ? kCodes6 : kCodes12) >> (5 * (j % 6))) & 31;
        if ((code & 1) != 0)
            return uvTransform(code >> 1, v.texcoord1().xy);
        return uvTransform(code >> 1, U.uv0(v));
    }

    public static void vertex(VertexIn v, inout Interpolants o)
    {
        C.tint(v, o);
        R.raw(v, o);
        [unroll]
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? pair(v, j + 1) : float2(0.0, 0.0);
            o.setTexcoord(kFirst + j / 2, float4(pair(v, j), second));
        }
    }
};

/// The one-sided banners' fade: the instance's TEXCOORD17.x alone (FadeUnfloored), over the
/// root's floored one.
public struct VfxInstanceFadeUnfloored : IVfxActorColor
{
    public static void tint(VertexIn v, inout Interpolants o)
    {
        o.setColor0(float4(FadeUnfloored.fade(v.texcoord17()), 0.0, 0.0, 0.0));
    }
};

/// `*_vertanim_noise_extrudedGlow`: W's move, then the surface pushed out along its normal by
/// Extruded Glow Distance, then the pulse (VertexPulse) on the pushed vertex.
public struct VertexExtrudedGlow<W : vertex::IAnim> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        W.displace(v, last, position, normal);
        position = position + mat(ExtrudedGlowDistance) * normal;
        VertexPulse.displace(v, last, position, normal);
    }
};

/// `prop_fwd_trans_basic_alphablend_doublesided_vertanim_banner`: VertexPropFlutter
/// (graphs/vertex/env/prop_motion.slang) raised by Vertex Offset Z before its push.
public struct VertexPropFlutterRaised<let kNoise : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float wind = vertex::localWind(mul(draw::objectFromWorldRotation(), scene::worldWind())).strength;
        float phase = ((mat(VertAnimSpeed) * 0.5) * scene::time() + position.z) + mat(RandomRange) * actor::animSeed();
        float scroll = phase * vertex::kBannerScroll;
        float noise = vertex::noiseMap.SampleLevel(d4Sampler0, uvTransform(kNoise, float2(scroll + position.y, scroll + position.z)), 0.0).x - 0.5;
        float wave = sin(mat(VertAnimFlutterWaveLength) * ((position.z + position.y) + phase));
        float3 dir = matOn(VertexAnimationUseVertNormal) ? normal : normalize(mat(VertAnimFlutterWaveDirection).xyz);
        float gust = (mat(VertAnimWindMultiplier) - 1.0) * powExp2(wind, vertex::kBannerGustPower) + 1.0;
        float alpha = v.color0().w;
        float amount = (mat(VertAnimNoiseIntensity) * (noise + mat(VertAnimTextureBasedWaveBias))) * alpha +
                       ((gust * alpha) * mat(VertAnimWaveAmp)) * (wave + mat(VertAnimWaveBias));
        position = float3(amount * dir.x + position.x, amount * dir.y + position.y, (mat(VertexOffsetZ) + position.z) + amount * dir.z);
    }
};

/// `bloodTransformation_hlsl`: the rest vertex turned about z by the actor's value (CBActor
/// 58.x, in turns), then about y by the material's emissive multiplier (in turns; the graph
/// wires it so), raised by Vertex Rotation X, jittered by the clock's fraction times Vertex
/// Offset Strength, squashed, and pushed on every axis by two noises (100 through transform 5,
/// 99 through 4, on the UV sets their zSwitches pick).
public struct VertexBloodTransformation : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float turn = actor::vfxValues().x * kTwoPi;
        float tilt = mat(EmissiveMultiplier) * kTwoPi;
        float ct = cos(turn), st = sin(turn), cl = cos(tilt), sl = sin(tilt);
        float3 p = position;
        float x1 = mad(p.y, st, ct * p.x);
        float y1 = mad(p.y, ct, -(p.x * st));
        float x2 = mad(p.z, -sl, x1 * cl);
        float z2 = (mat(VertexRotationX) * vertex::kBloodRiseScale + vertex::kBloodRiseBase) + mad(p.z, cl, x1 * sl);
        float3 jitter = frac((scene::time() * 0.5) * p) * mat(VertexOffsetStrength);
        float3 moved = float3(jitter.x + x2, jitter.y + y1, z2 + jitter.z);
        float noise = ((mat(NoiseMultiplyContrastFactorVertexAnimation) * vertex::kBloodNoiseReach) *
                       vertex::noise4Map.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), 5), 0.0).x) *
                      vertex::noise3Map.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), 4), 0.0).x;
        position = noise + moved * vertex::kBloodSquash;
    }
};

/// `lacuni_trapper_bola_hlsl`: the bola's six pieces, by the row its vertex sits in (y over 1,
/// under -1, or between) and its side (x over kBolaRightEdge). A row's pieces are brought to
/// the middle row and tilted by the row's angle; a right piece is brought left and spun by
/// Vertex Rotation X, a left one by it times its x. All wobble on z with the clock, and the
/// whole is scaled down. The vertex is taken from where the object's own origin sits.
public struct VertexBolaSwing : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3x4 fromWorld = draw::objectFromWorld();
        float3 origin = mul(draw::objectFromWorldRotation(), ObjectOrigin.origin(v));
        float3 local = (position - float3(fromWorld[0].w, fromWorld[1].w, fromWorld[2].w)) - origin;
        float2 at = local.xy;
        float tilt = vertex::kBolaTiltMiddle;
        if (local.y > 1.0)
        {
            at.y = local.y - 2.0;
            tilt = vertex::kBolaTiltTop;
        }
        else if (local.y < -1.0)
        {
            at.y = local.y + 2.0;
            tilt = vertex::kBolaTiltBottom;
        }
        float spin = mat(VertexRotationX) * (local.x * vertex::kBolaSwingFalloff);
        if (local.x > vertex::kBolaRightEdge)
        {
            at.x = (local.x - 2.0) + vertex::kBolaRightShift;
            spin = mat(VertexRotationX);
        }
        float turn = spin * vertex::kBolaTurn;
        float ct = cos(turn), st = sin(turn), ca = cos(tilt), sa = sin(tilt);
        float wobble = sin((at.y + scene::time() * vertex::kBolaWobbleRate) + at.x) * vertex::kBolaWobble;
        float x1 = mad(at.y, sa, ca * at.x);
        float y1 = mad(at.y, ca, -(at.x * sa));
        position = float3(mad(y1, st, x1 * ct), mad(y1, ct, -(st * x1)), local.z + wobble) * vertex::kBolaScale;
    }
};

/// The `_eyelid_movement` blink: about two eyes mirrored across y (Env Start Position, and its
/// y negated), the lids close over two waves at Speed and 0.3867 of it, by Env Eyelid Offset
/// Initial plus the waves' closing times Variance: the lid above the eyes' height moves up by
/// it, the one below down, and both draw back by local offset x, as far as the vertex sits
/// inside either eye's sphere (eyelidMask; the 2 - both masks, so whole outside both).
public struct VertexEyelidBlink : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 p = position;
        float3 eye = float3(mat(EnvStartPositionX), mat(EnvStartPositionY), mat(EnvStartPositionZ));
        float t = scene::time();
        float slow = saturate((sin((mat(Speed) * vertex::kEyelidSecondRate) * t) + 2.0) * vertex::kEyelidBlinkScale);
        float fast = saturate((sin(t * mat(Speed)) + 2.0) * vertex::kEyelidBlinkScale);
        float dx = p.x - eye.x, dz = p.z - eye.z;
        float mirrored = vertex::eyelidMask(sqrt((dz * dz + (eye.y + p.y) * (eye.y + p.y)) + dx * dx));
        float own = vertex::eyelidMask(sqrt((dz * dz + (p.y - eye.y) * (p.y - eye.y)) + dx * dx));
        float lids = 2.0 - (own + mirrored);
        float closing = ((3.0 - fast * 2.0) * (3.0 - slow * 2.0)) * ((slow * fast) * (slow * fast)); // formula: two smoothsteps
        float amount = mat(EnvEyelidOffsetInitial) + closing * mat(EnvEyelidOffsetVariance);
        float upper = p.z < eye.z ? 0.0 : 1.0;
        position = float3(p.x - lids * mat(LocalOffsetX), p.y, ((lids * upper) * amount + p.z) - (lids * (1.0 - upper)) * amount);
    }
};

/// `prop_opaque_scale_wipe_vertAnim`: graphs/vertex/env/prop_motion.slang's VertexScaleFlow
/// held still: the vertex scaled about its pivot (the colour ×2−1, zxy, by `value`) by texture
/// 87's red at transform 1 on uv1, boosted by twice texture 108's (transform 4 on uv1) plus 2,
/// to at most whole.
public struct VertexScaleWipe : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 pivot = mat(Value) * toSigned(v.color0().zxy);
        float2 uv1 = v.texcoord1().xy;
        float boost = vertex::maskMap.SampleLevel(d4Sampler1, uvTransform(4, uv1), 0.0).x * 2.0 + 2.0;
        float scale = saturate(vertex::scaleFlowMap.SampleLevel(d4Sampler0, uvTransform(1, uv1), 0.0).x * boost);
        position = scale * (position - pivot) + pivot;
    }
};

/// `scene_fwd_editModeGizmo`: the instanced gizmo scaled about its origin by how far from the
/// camera its unscaled vertex sits: a third (vertex::kGizmoShrinkFloor) nearer than Edit Mode
/// Gizmo Shrink Distance less Width, whole past it plus Width, a smoothstep between.
public struct VertexGizmoShrink : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float depth = -vertex::applyRow(vertex::composeRow(scene::view()[2], w0, w1, w2), position);
        float width = mat(EditModeGizmoShrinkWidth);
        float t = saturate(((depth + width) - mat(EditModeGizmoShrinkDistance)) / (width * 2.0));
        float size = ((t * t) * vertex::kGizmoShrinkSpan) * (3.0 - t * 2.0) + vertex::kGizmoShrinkFloor; // formula: smoothstep
        position = position * size;
    }
};

/// graphs/vertex/vfx/actor_effects.slang's VfxInstanceLastClipRaw for an instance A moves: R's
/// raw values, then where A put the stream's point last frame at TEXCOORD4, through the
/// instance's last rows (TEXCOORD9..11) under last frame's view, and its projection.
public struct VfxInstanceMovedLastClipRaw<A : vertex::IAnim, R : IWindNoiseRaw> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float3 p = v.position().xyz;
        float3 n = v.normal().xyz;
        A.displace(v, true, p, n);
        float4x4 lastView = scene::prevView();
        float4 w0 = v.texcoord9(), w1 = v.texcoord10(), w2 = v.texcoord11();
        o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(vertex::composeRow(lastView[0], w0, w1, w2), p),
                                               vertex::applyRow(vertex::composeRow(lastView[1], w0, w1, w2), p),
                                               vertex::applyRow(vertex::composeRow(lastView[2], w0, w1, w2), p))));
    }
};

/// `IGC_trans_pbr_world_position_opacity_eyelid_movement`: G's sets, then the opacity by height
/// at TEXCOORD18: 1 less Env World Position Influence times how far the skinned vertex (before
/// the blink) sits below the low line or above the line (vertex::heightBand of each).
public struct VfxHeightOpacityUvs<G : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float z = VfxActorSkinnedSpace.position(v).z;
        float below = 1.0 - vertex::heightBand(z, mat(EnvLocalPositionLineLowHeight), mat(EnvLocalPositionLineLowWidth));
        float above = vertex::heightBand(z, mat(EnvLocalPositionLineHeight), mat(EnvLocalPositionLineWidth));
        o.setTexcoord18(float4(1.0 - mat(EnvWorldPositionInfluence) * saturate(below + above), 0.0, 0.0, 0.0));
    }
};

/// The dissolving props' raw values, as graphs/vertex/env/object_uvs.slang's PropDissolveUvs
/// carries them: the stream's point at TEXCOORD7, the appearance's box in world space at 8,
/// then uv0 at 9.
public struct VfxPropBoxRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        float3x4 world = draw::world();
        o.setTexcoord7(v.position());
        o.setTexcoord8(vertex::boxInWorld(world[0], world[1], world[2]));
        o.setTexcoord9(float4(v.texcoord0().xy, 0.0, 0.0));
    }
};

/// The camera-facing footage planes (`IGC_Footage_CamFacing`, `..._cam_facing`): uv0 spread
/// about the instance's origin across the camera, Actor Scale X times the instance's x scale wide
/// and Actor Scale Y times its z scale high, upright in the world (its side level, its up toward
/// world z), turned into the object by the instance's normal matrix (TEXCOORD13..15) with
/// the normal toward the camera.
public struct VertexCamFacing : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float3x3 toObject = float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz);
        float3 toEye = scene::vfxEyePosition() - float3(w0.w, w1.w, w2.w);
        float3 side = cross(toEye, float3(0.0, 0.0, 1.0));
        float3 up = cross(toEye, side);
        float width = sqrt(w0.x * w0.x + w1.x * w1.x + w2.x * w2.x) * mat(ActorScaleX);
        float height = mat(ActorScaleY) * sqrt(w0.z * w0.z + w1.z * w1.z + w2.z * w2.z);
        float2 at = v.texcoord0().xy * 2.0 - 1.0;
        float3 across = ((side * at.x) * -width) * rsqrt(dot(side, side));
        float3 along = ((up * at.y) * rsqrt(dot(up, up))) * height;
        position = mul(across + along, toObject);
        normal = mul(normalize(toEye), toObject);
    }
};

/// G's sets, then the camera-facing plane's tangent over the root's: the camera's up turned
/// into the object as VertexCamFacing turns its plane, through F's frame.
public struct VfxCamFacingTangent<G : vertex::IGraph, F : vertex::INormalFrame> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float4x4 view = scene::view(), fromView = scene::inverseView();
        float4 w0 = v.texcoord5(), w1 = v.texcoord6(), w2 = v.texcoord7();
        float3x3 toView = F.frame(v, float3x3(vertex::composeRow(view[0], w0, w1, w2).xyz, vertex::composeRow(view[1], w0, w1, w2).xyz,
                                              vertex::composeRow(view[2], w0, w1, w2).xyz));
        float3x3 toObject = float3x3(v.texcoord13().xyz, v.texcoord14().xyz, v.texcoord15().xyz);
        float3 cameraUp = mul(float3(fromView[0].y, fromView[1].y, fromView[2].y), toObject);
        o.setTexcoord2(vertex::tangentOut(mul(toView, cameraUp), v.tangent().w));
    }
};

/// VfxRestLastClipRaw for a surface A moves: R's raw values, then where A put the stream's
/// point last frame at TEXCOORD4, through last frame's world view and projection.
public struct VfxMovedLastClipRaw<A : vertex::IAnim, R : IWindNoiseRaw> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float3 p = v.position().xyz;
        float3 n = v.normal().xyz;
        A.displace(v, true, p, n);
        float4x4 lastWorldView = draw::prevWorldView();
        o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(lastWorldView[0], p), vertex::applyRow(lastWorldView[1], p),
                                               vertex::applyRow(lastWorldView[2], p))));
    }
};
