// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of the weapon trails, the mesh ropes, the portals and the unique effect
// actors' forward forms (V5 round 3, fork V2): the raw values each passes before its pairs
// (graphs/vertex/vfx/actor_blend_moved.slang's VfxActorRawListUvs), and their fresnels.

#include "prelude.slangh"
__include "graphs/vertex/vfx/actor_blend_moved";
__include "graphs/vertex/wind_noise";

#ifndef D4_S_rigDataSampler
#define D4_S_rigDataSampler s0
#endif
#ifndef D4_S_rigPivotSampler
#define D4_S_rigPivotSampler s1
#endif
// The driven rig's samplers, apart from the wind's: its driven values' and time offsets', and
// its pivots' (their registers per slot, from the translator).
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_rigDataSampler, 2)]]
#endif
SamplerState rigDataSampler : register(D4_S_rigDataSampler);
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_rigPivotSampler, 2)]]
#endif
SamplerState rigPivotSampler : register(D4_S_rigPivotSampler);

namespace diablo4::vertex
{
/// The storm's sphere: its soft edge spans this many times Sphere Mask Softness.
static const float kStormSoftnessScale = 3.0;
/// The dark shroud's switch: a vertex is in where 0.51 less its red, plus the actor's value,
/// reaches 0.5 (its red at most 0.01 over the value).
static const float kShroudSwitchBias = asfloat(0x3F028F5Cu); // 0.51
/// The boss portal's slope probes reach this many texels to each side; its swell breathes at
/// this rate a second and depth, and pushes this many metres per unit.
static const float kPortalProbeTexels = asfloat(0x41855556u); // 16.6667
static const float kPortalBreathRate = asfloat(0x3F333333u); // 0.7
static const float kPortalBreathDepth = asfloat(0x3ECCCCCDu); // 0.4
static const float kPortalPushScale = asfloat(0x3A83126Fu); // 0.001
/// The driven rig's value counts ten times its map's.
static const float kRigDrivenScale = 10.0;

/// The boss portal's UV distortion: the material's distortion map (10).
public property Texture2D<float4> portalDistortionMap { get { return tex10; } }
/// The driven rig's maps: a level's driven value, read at its phase (texture 197), and a
/// vertex's time offset (texture 109, the world dye mask's slot).
public property Texture2D<float4> rigDrivenMap { get { return tex197; } }
public property Texture2D<float4> rigTimeOffsetMap { get { return worldDyeMask; } }

/// A driven level's value at its pivot's phase [inferred: a wing's beat]: the driven map's red
/// at (phase, phase), times Driven Data Strength.
[ForceInline]
float rigDriven(float phase)
{
    return rigDrivenMap.SampleLevel(rigDataSampler, float2(phase, phase), 0.0).x * mat(VertAnimVRIGDrivenDataStrength);
}

/// The driven rig's level @p row rows from the top: its pivot, and its phase in w.
[ForceInline]
float4 rigDrivenPivot(float u, float row, float rows)
{
    return rigPivotMap.SampleLevel(rigPivotSampler, float2(u, row / rows), 1.0);
}

/// A step of kPortalProbeTexels texels of @p map, across and up.
[ForceInline]
float2 portalProbeStep(Texture2D<float4> map)
{
    uint width, height;
    map.GetDimensions(width, height);
    return float2(kPortalProbeTexels / float(int(width)), kPortalProbeTexels / float(int(height)));
}
} // namespace diablo4::vertex

/// `vfx_actor_unique_mephisto_bubble`: VertexWsNoise's positional noise (graphs/vertex/env/
/// prop_motion.slang) alone. Where Env Static Use Local Position is on, the world point goes
/// back into the object through its whole inverse (translation and the seed added after the
/// turn). The bloat along the normal and the noise's push add to the point in the game's
/// order per lane.
public struct VfxBubbleNoise : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 inWorld = vertex::applyRows(draw::world(), position);
        float3x4 fromWorld = draw::objectFromWorld();
        float3 local = (float3(fromWorld[0].w, fromWorld[1].w, fromWorld[2].w) + actor::animSeed()) +
                       mul(draw::objectFromWorldRotation(), inWorld);
        float3 drift = mat(Speed) * float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float3 noiseAt = (matOn(EnvStaticUseLocalPosition) ? local : inWorld) * mat(NoiseScale) + drift * scene::time();
        float3 noise = float3(vertex::valueNoise(noiseAt), vertex::valueNoise(noiseAt * mat(NoiseScaleMultiplierY)),
                              vertex::valueNoise(noiseAt * mat(NoiseScaleMultiplierZ)));
        float bloat = mat(VertexBloatAmount);
        float weight = vertex::kInstanceNoiseWeight;
        float amount = (bloat * dot(noise, float3(weight, weight, weight)) - bloat) * mat(NoiseBloatInfluence) + bloat;
        float3 bloated = normal * amount;
        float3 push = mat(VertexOffsetStrength) * toSigned(noise);
        position = float3((bloated.x + position.x) + push.x, (push.y + position.y) + bloated.y,
                          (push.z + position.z) + bloated.z);
    }
};

/// `vfx_actor_unique_lilithCascade`: the vertex pushed along its normal by Vertex Bloat Amount.
public struct VfxVertexBloat : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        position = position + normal * mat(VertexBloatAmount);
    }
};

/// `vfx_andariel_stormDamage`: the vertex sinks by up to 1 inside a sphere about the object's
/// origin, of Sphere Mask Radius halved and scaled by the effect's third value, kInset less
/// Offset (the `_power` form's 3), its edge fading over kStormSoftnessScale times Sphere Mask
/// Softness. The value is the actor's (actor::vfxValues) or, kInstance, the instance's
/// (TEXCOORD16.z), each scaled in its program's order.
public struct VfxStormSink<let kInstance : bool, let kInset : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float radius = kInstance ? (v.texcoord16().z * 0.5) * mat(SphereMaskRadius)
                                 : (mat(SphereMaskRadius) * 0.5) * actor::vfxValues().z;
        float start = kInset == 0 ? -mat(Offset) : float(kInset) - mat(Offset);
        float reach = sqrt((position.x * position.x + position.y * position.y) + position.z * position.z);
        float edge = saturate(((start - radius) + reach) / (mat(SphereMaskSoftness) * vertex::kStormSoftnessScale));
        position.z = position.z - saturate(1.0 - edge);
    }
};

/// The forms that pass no fresnel: the linear vertex colour, R's raw values, then kCount pairs
/// from TEXCOORD kFirst (7 on) as vfxListPair reads kUv1At, kUv1Of and kShiftAt. The values R
/// passes after the pairs stay theirs.
public struct VfxActorRawPairs<R : IWindNoiseRaw, let kFirst : int, let kCount : int, let kUv1At : int, let kUv1Of : int,
                               let kShiftAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        R.raw(v, o);
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? vertex::vfxListPair(v, j + 1, kUv1At, kUv1Of, kShiftAt) : float2(0.0, 0.0);
            o.setTexcoord(kFirst + j / 2, float4(vertex::vfxListPair(v, j, kUv1At, kUv1Of, kShiftAt), second));
        }
    }
};

/// The mesh ropes with no pair per meter: VfxRopeUvs's raw values (the dissolve value from
/// COLOR1.w, the effect's values from TEXCOORD1 at TEXCOORD7), which read no rope length.
public struct VfxRopeRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord3(float4(v.color1().w, 0.0, 0.0, 0.0));
        o.setTexcoord7(v.texcoord1());
    }
};

/// `rope_blend_lightning`: VfxRopeRaw, and the second vertex colour in linear on COLOR1.
public struct VfxRopeColor1Raw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxRopeRaw.raw(v, o);
        float4 color = v.color1();
        o.setColor1(float4(gammaDecode(color.xyz), color.w));
    }
};

/// The space's own raw values (S.raw), as VfxActorListUvs passes them.
public struct VfxActorSpaceRaw<S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o) { S.raw(v, o); }
};

/// S's raw values and uv0 at TEXCOORD7.
public struct VfxActorUv0Raw<S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        S.raw(v, o);
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
    }
};

/// S's raw values and uv1 at TEXCOORD7.
public struct VfxActorUv1Raw<S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        S.raw(v, o);
        o.setTexcoord7(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};

/// S's raw values, uv0 at TEXCOORD7 and uv1 at 8 (the portals).
public struct VfxActorUv01Raw<S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxActorUv0Raw<S>.raw(v, o);
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};

/// S's raw values and the stream's object-space point at TEXCOORD7.
public struct VfxActorPositionRaw<S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        S.raw(v, o);
        o.setTexcoord7(v.position());
    }
};

/// The instance's dissolve value (TEXCOORD17.z), the stream's object-space point at TEXCOORD7
/// and the effect's values (TEXCOORD16) at 8.
public struct VfxInstancePositionValuesRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord3(float4(v.texcoord17().z, 0.0, 0.0, 0.0));
        o.setTexcoord7(v.position());
        o.setTexcoord8(v.texcoord16());
    }
};

/// The instance's dissolve value (TEXCOORD17.z), uv0 at TEXCOORD7 and the effect's values
/// (TEXCOORD16) at 8.
public struct VfxInstanceUv0ValuesRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord3(float4(v.texcoord17().z, 0.0, 0.0, 0.0));
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(v.texcoord16());
    }
};

/// R's raw values, then the object's origin in the world at TEXCOORD kAt and, where the
/// program declares it, again across kAt's w and kAt + 1's xy (the portals pass it twice).
public struct VfxActorOriginRaw<R : IWindNoiseRaw, let kAt : int> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float3 origin = ObjectOrigin.origin(v);
        o.setTexcoord(kAt, float4(origin, origin.x));
        o.setTexcoord(kAt + 1, float4(origin.yz, 0.0, 0.0));
    }
};

/// The rogue's shadow clones: R's raw values, then where the vertex stood last frame at
/// TEXCOORD4: skinned by last frame's bones, through last frame's world view and projection.
public struct VfxActorLastClipRaw<R : IWindNoiseRaw> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float3 last = mul(vertex::blendBones(gTemporalBones, v.blendIndices(), v.blendWeight()), v.position());
        float4x4 lastWorldView = draw::prevWorldView();
        o.setTexcoord4(vertex::prevClip(float3(vertex::applyRow(lastWorldView[0], last),
                                               vertex::applyRow(lastWorldView[1], last),
                                               vertex::applyRow(lastWorldView[2], last))));
    }
};

/// R's raw values, then F's fresnel of S's vertex at TEXCOORD kAt.
public struct VfxActorFresnelRaw<R : IWindNoiseRaw, S : IVfxActorSpace, F : IVfxVertexFresnel, let kAt : int>
    : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        o.setTexcoord(kAt, F.value(vfxVertexFacing(S.world(v), S.position(v), S.normal(v))));
    }
};

/// `_deathTrap`: R's raw values, then S's object-space normal with F's first fresnel lane in w
/// at TEXCOORD kAt.
public struct VfxActorNormalFresnelRaw<R : IWindNoiseRaw, S : IVfxActorSpace, F : IVfxVertexFresnel, let kAt : int>
    : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float3 n = S.normal(v);
        o.setTexcoord(kAt, float4(n, F.value(vfxVertexFacing(S.world(v), S.position(v), n)).x));
    }
};

/// `vfx_actor_unique_dark_shroud`: R's raw values, then S's fresnels: the colour's twice, the
/// alpha's and a switch at TEXCOORD14, the emissive's at TEXCOORD15. The switch is 1 where the
/// vertex colour's red is at most 0.01 over the actor's second effect value [inferred: how far
/// the shroud has formed, a vertex's red its turn].
public struct VfxShroudFresnelRaw<R : IWindNoiseRaw, S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        float l = log2(vfxVertexFacing(S.world(v), S.position(v), S.normal(v)));
        float color = vfxFresnelTerm(l, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor));
        float alpha = vfxFresnelTerm(l, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float formed = (vertex::kShroudSwitchBias - v.color0().x) + actor::vfxValues().y < 0.5 ? 0.0 : 1.0;
        o.setTexcoord14(float4(color, color, alpha, formed));
        o.setTexcoord15(float4(vfxFresnelTerm(l, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive),
                                              mat(FresnelInverseEmissive)),
                               0.0, 0.0, 0.0));
    }
};

/// `vfx_actor_unique_resurrect_godRay_actor_cameraFade`: the surface pushed along its normal by
/// Offset times Noise 3's red at uv0's third transform.
public struct VfxNoisePush : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float push = mat(Offset) * vertex::noise3Map.SampleLevel(d4Sampler0, uvTransform(2, v.texcoord0().xy), 0.0).x;
        position = position + normal * push;
    }
};

/// A VAT form's vertex (roots/vfx/actor_unique_vs.slang) for its fresnel: P's pose moved by A,
/// with the pose's own normal (the game's fresnel takes the mesh's, not the texture's); its
/// dissolve value as any actor form's.
public struct VfxVatSpace<P : vat::IPose, A : vat::IAnim> : IVfxActorSpace
{
    public static float3x4 world(VertexIn v) { return draw::world(); }
    public static float3 position(VertexIn v)
    {
        float3 p, n, t;
        P.pose(v, p, n, t);
        A.displace(v, p, n, t);
        return p;
    }
    public static float3 normal(VertexIn v)
    {
        float3 p, n, t;
        P.pose(v, p, n, t);
        return n;
    }
    public static void raw(VertexIn v, inout Interpolants o) { VfxActorSkinnedSpace.raw(v, o); }
};

/// `vfx_bossPortal_shader`: the surface swells along its normal by the noise's green where the
/// UV distortion (the distortion map at uv0's eighth transform, Noise 3 at the third turned a
/// quarter) moves uv0's first transform, masked by Mask 1's red at the ninth; and by the noise's
/// blue at uv0, breathing with the time. Its normal leans by the slope of the masked noise
/// (Offset) and the raw noise's blue (Offset2), probed to each side, times Normal 1 Power, the
/// lean through the tangent's z and y [inferred: the game's own axes].
public struct VfxBossPortalSwell : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float2 uv = v.texcoord0().xy;
        float2 at = uvTransform(0, uv);
        float2 noiseStep = vertex::portalProbeStep(vertex::noiseMap);
        float2 maskStep = vertex::portalProbeStep(vertex::maskMap);
        Texture2D<float4> noise = vertex::noiseMap;
        Texture2D<float4> mask = vertex::maskMap;
        float noiseUp = noise.SampleLevel(d4Sampler1, float2(at.x, noiseStep.y + at.y), 0.0).y;
        float noiseRight = noise.SampleLevel(d4Sampler1, float2(noiseStep.x + at.x, at.y), 0.0).y;
        float noiseLeft = noise.SampleLevel(d4Sampler1, float2(at.x - noiseStep.x, at.y), 0.0).y;
        float noiseDown = noise.SampleLevel(d4Sampler1, float2(at.x, at.y - noiseStep.y), 0.0).y;
        float rawUp = noise.SampleLevel(d4Sampler1, float2(uv.x, noiseStep.y + uv.y), 0.0).z;
        float rawRight = noise.SampleLevel(d4Sampler1, float2(noiseStep.x + uv.x, uv.y), 0.0).z;
        float rawLeft = noise.SampleLevel(d4Sampler1, float2(uv.x - noiseStep.x, uv.y), 0.0).z;
        float rawDown = noise.SampleLevel(d4Sampler1, float2(uv.x, uv.y - noiseStep.y), 0.0).z;
        float maskUp = mask.SampleLevel(d4Sampler1, float2(uv.x, maskStep.y + uv.y), 0.0).x;
        float maskRight = mask.SampleLevel(d4Sampler1, float2(maskStep.x + uv.x, uv.y), 0.0).x;
        float maskLeft = mask.SampleLevel(d4Sampler1, float2(uv.x - maskStep.x, uv.y), 0.0).x;
        float maskDown = mask.SampleLevel(d4Sampler1, float2(uv.x, uv.y - maskStep.y), 0.0).x;
        float slopeX = (mat(Offset) * (maskRight * noiseRight - maskLeft * noiseLeft) + mat(Offset2) * rawRight) -
                       mat(Offset2) * rawLeft;
        float slopeY = (mat(Offset) * (maskUp * noiseUp - maskDown * noiseDown) + mat(Offset2) * rawUp) -
                       mat(Offset2) * rawDown;

        float2 warp = mat(UVDistortionShapeStrength) *
                      (vertex::portalDistortionMap.SampleLevel(d4Sampler0, uvTransform(7, uv), 0.0).xy + 0.5);
        float2 turned = uvTransform(2, uv);
        float shape2 = mat(UVDistortionShape2Strength) *
                       vertex::noise3Map.SampleLevel(d4Sampler0, float2(1.0 - turned.y, turned.x), 0.0).x;
        float2 swirl = float2((shape2 + at.x) + warp.x, (shape2 + at.y) + warp.y);
        float breath = sin(scene::time() * vertex::kPortalBreathRate) * vertex::kPortalBreathDepth + 1.0;
        float swirled = noise.SampleLevel(d4Sampler1, swirl, 0.0).y * mat(Offset);
        float masked = swirled * mask.SampleLevel(d4Sampler0, uvTransform(8, uv), 0.0).x;
        float push = ((mat(Offset2) * breath) * noise.SampleLevel(d4Sampler1, uv, 0.0).z + masked) *
                     vertex::kPortalPushScale;

        float3 lean = float3(1.0, mat(Normal1Power) * slopeX, mat(Normal1Power) * slopeY);
        float r = rsqrt(dot(lean, lean));
        float4 t = v.tangent();
        position = position + normal * push;
        normal = float3(r, (lean.y * t.z) * r, (lean.z * t.y) * r);
    }
};

/// `vfx_actor_unique_blend_uber_lit_pbr_vertexAnim_vrig_wings_skinEnabled_noDOF`: the vertex
/// rig's top two levels driven [inferred: a wing's beat], with VertexWindNoise between them.
/// Each level turns the bind-pose point about its pivot by Rotation Strength (signed by the
/// pivot's phase) times the cosine of its clock at Rotation Speed: the time less the vertex's
/// offset (texture 109 at uv0's eighth transform, times Time Offset Strength) and the actor's
/// seed, plus the level's driven value. The third level's axis leans off the pivot's direction
/// by that value, the second's off x. Their offsets ride on the skinned point, the third's
/// before the wind (which reads the skinned normal), the second's after; the normal turns with
/// both.
public struct VfxRigDrivenWind<let kNoise4 : int, let kNoise3 : int, let kMask : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float rows = vertex::vrigRows();
        float u = v.texcoord1().x;
        float clock = (scene::time() - vertex::rigTimeOffsetMap.SampleLevel(rigDataSampler, uvTransform(7, v.texcoord0().xy),
                                                                             0.0).x * mat(VertAnimVRIGTimeOffsetStrength)) -
                      actor::animSeed();

        float4 pivot3 = vertex::rigDrivenPivot(u, vertex::kRigLevel3Row, rows);
        float drive3 = vertex::rigDriven(pivot3.w + actor::animSeed()) * vertex::kRigDrivenScale;
        float3 dir = normalize(pivot3.xyz);
        float3 axis3 = normalize(normalize(float3(dir.x + (1.0 - drive3), dir.y - drive3, dir.z)));
        vertex::AxisTurn level3 = vertex::axisTurn(pivot3.xyz, axis3,
                                                   (mat(VertAnimVRIGLevel3RotationStrength) * float(sign(pivot3.w))) *
                                                       cos((clock + drive3) * mat(VertAnimVRIGLevel3RotationSpeed)));

        float4 pivot2 = vertex::rigDrivenPivot(u, vertex::kRigLevel2Row, rows);
        float driven2 = vertex::rigDriven(pivot2.w + actor::animSeed());
        float drive2 = driven2 * vertex::kRigDrivenScale;
        float3 axis2 = normalize(normalize(float3(2.0 - drive2, driven2 * -vertex::kRigDrivenScale, 0.0)));
        vertex::AxisTurn level2 = vertex::axisTurn(pivot2.xyz, axis2,
                                                   (mat(VertAnimVRIGLevel2RotationStrength) * float(sign(pivot2.w))) *
                                                       cos(mat(VertAnimVRIGLevel2RotationSpeed) * (clock + drive2)));

        float uv1y = v.texcoord1().y;
        float mask3 = min(max(uv1y - 2.0, 0.0), 1.0);
        float mask2 = min(max(uv1y - 1.0, 0.0), 1.0);
        float3 bind = v.position().xyz;
        float3 lift3 = mask3 * level3.delta(bind);
        float3 lifted = lift3 + bind;
        position = position + lift3;
        windNoiseDisplace<WindNoiseDrawSpace>(v, WindNoiseSkinned.tangent(v, last), normal, kNoise4, kNoise3, kMask, position);
        position = position + mask2 * level2.delta(lifted);
        normal = level2.turn(level3.turn(normal, mask3), mask2);
    }
};

/// S's raw values, the object-space point (TEXCOORD7) and uv1 (TEXCOORD8).
public struct VfxActorPositionUv1Raw<S : IVfxActorSpace> : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        VfxActorPositionRaw<S>.raw(v, o);
        o.setTexcoord8(float4(v.texcoord1().xy, 0.0, 0.0));
    }
};

/// The forms whose pairs vfxListPair cannot spell (a uv0 transform out of turn): the linear
/// vertex colour, R's raw values, then kCount pairs from TEXCOORD kFirst. Pair j's code is the
/// five bits at 5 * (j % 6) of kCodes0 (pairs 0..5) or kCodes6: transform code >> 1, on uv1
/// where code & 1, else on uv0.
public struct VfxActorCodedPairs<R : IWindNoiseRaw, let kFirst : int, let kCount : int, let kCodes0 : int,
                                 let kCodes6 : int> : vertex::IGraph
{
    static float2 pair(VertexIn v, int j)
    {
        int code = ((j < 6 ? kCodes0 : kCodes6) >> (5 * (j % 6))) & 31;
        return uvTransform(code >> 1, (code & 1) != 0 ? v.texcoord1().xy : v.texcoord0().xy);
    }

    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        R.raw(v, o);
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? pair(v, j + 1) : float2(0.0, 0.0);
            o.setTexcoord(kFirst + j / 2, float4(pair(v, j), second));
        }
    }
};
