// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P30's actor shaders (fork F) that ActorUvs and the
// env list do not route.

#include "prelude.slangh"
__include "graphs/vertex/actor/creature_motion";

namespace diablo4::vertex
{
/// The celestial rim: one minus the facing to the tenth.
static const float kCelestialRimPower = 0.1;
/// The swarmer seed's spin (half-turns a second, and a seed's start) and the
/// scale of its turned place.
static const float kSeedSpinRate = 0.3;
static const float kSeedSpinStart = 12.0;
static const float kSeedPlaceScale = 0.6;
/// The malignant tube: u's rate where the blue is gone, v's over the blue (a span
/// over a floor), and the glow's spans and floors over the red and the inverted blue.
static const float kTubeRateU = 0.1;
static const float kTubeRateVSpan = 0.15;
static const float kTubeRateVFloor = 0.05;
static const float kTubeGlowRedSpan = 0.8;
static const float kTubeGlowRedFloor = 0.2;
static const float kTubeGlowBlueSpan = 0.6;
static const float kTubeGlowBlueFloor = 0.4;
} // namespace diablo4::vertex

/// The actors' raw halves and the raw normal at TEXCOORD kNormal, to lead an
/// env list (EnvUvList) of the transforms after them.
public struct ActorRawNormalAt<let kNormal : int> : IEnvRawUvs
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        vertex::actorRaw(v, o);
        o.setTexcoord(kNormal, float4(v.normal().xyz, 0.0));
    }
};

/// `pet_spiritborn_ruler_dissolve`: ActorUvs<11, 11>, the actor's dissolve
/// [inferred: CBActor 0.x, as the VFX actors'] on TEXCOORD3 in place of the
/// fade, and on TEXCOORD18 the cylinder's cap weight (the skinned normal's
/// component along the projection axis, squared) and whether the vertex sits
/// above the height cutoff (z over the bounds' half height, to 0..1).
public struct RulerDissolveUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        ActorUvs<11, 11>.vertex(v, o);
        o.setTexcoord3(float4(actor::effectValue(), 0.0, 0.0, 0.0));
        float3x4 skin = vertex::blendBones(gBones, v.blendIndices(), v.blendWeight());
        float3 p = mul(skin, v.position());
        float3 n = mul((float3x3)skin, v.normal().xyz);
        float axis = mat(CylindricalUVProjectionDirection);
        float along = axis == CylinderAxis.Z ? n.z
                    : axis == CylinderAxis.Y ? n.y
                    : axis == CylinderAxis.X ? n.x
                    : n.z;
        float halfHeight = (actor::boundsMax().z - actor::boundsMin().z) * 0.5;
        o.setTexcoord18(float4(along * along, ceil(((p.z / halfHeight) * 0.5 + 0.5) - mat(HeightCutoff)), 0.0, 0.0));
    }
};

/// `hero_opaque_cloth_twitch`: ActorUvs<10, 12>, then the eye's twitch on
/// TEXCOORD17 (ActorTwitchUvs, its mask through transform 11).
public struct ClothTwitchUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        ActorTwitchUvs<ActorUvs<10, 12>, 11, 17>.vertex(v, o);
    }
};

/// G's halves, then the eye's twitch on TEXCOORD kAt. Texture 109 through
/// transform kMask holds the twitch's mask (x) and its direction (yz, about
/// 0.5); the mask seeds a hash and offsets the jitter's phase. Transform 2's
/// UV, moved by the twitch, rides in yz, the mask's sign in x.
public struct ActorTwitchUvs<G : vertex::IGraph, let kMask : int, let kAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float2 uv0 = v.texcoord0().xy;
        float2 maskUv = uvTransform(kMask, uv0);
        float mask = worldDyeMask.SampleLevel(d4Sampler1, maskUv, 0.0).x;
        float2 dir = worldDyeMask.SampleLevel(d4Sampler0, maskUv, 0.0).yz - 0.5;
        actor::EyeTwitch twitch = actor::eyeTwitch(mask, dir, scene::time() * mat(EyeballTwitchSpeed));
        o.setTexcoord(kAt, float4(float(sign(mask)), twitch.moved(uvTransform(2, uv0)), 0.0));
    }
};

/// G's halves, then at TEXCOORD kAt F's fresnel of the skinned vertex, as the
/// VFX actors take it (vfxVertexFacing).
public struct ActorFresnelUvs<G : vertex::IGraph, F : IVfxVertexFresnel, let kAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float facing = vfxVertexFacing(draw::world(), VfxActorSkinnedSpace.position(v), VfxActorSkinnedSpace.normal(v));
        o.setTexcoord(kAt, F.value(facing));
    }
};

/// The plain fresnel (`mount_opaque_vfxLayer_ditherBlur`).
public struct ActorFresnelPlain : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(vfxFresnelTerm(log2(facing), mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse)), 0.0, 0.0,
                      0.0);
    }
};

/// The emissive mask's fresnel at its strength (`monster_opaque_emissiveUV1`).
public struct ActorFresnelMaskEmissive : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(vfxFresnelTerm(log2(facing), mat(MaskFresnelPowerEmissive), mat(MaskFresnelSlopeEmissive),
                                     mat(MaskFresnelInverseEmissive)) * mat(MaskFresnelStrengthEmissive),
                      0.0, 0.0, 0.0);
    }
};

/// `mount_opaque_pbr_celetial_ditherBlur`: G's halves, then on TEXCOORD18 the
/// object's origin in view space and the rim's falloff (one minus the facing
/// to the tenth).
public struct CelestialOriginUvs<G : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float3x4 world = draw::world();
        float4x4 view = scene::view();
        float3 origin = float3(world[0].w, world[1].w, world[2].w);
        float facing = vfxVertexFacing(world, VfxActorSkinnedSpace.position(v), VfxActorSkinnedSpace.normal(v));
        o.setTexcoord18(float4(vertex::applyRow(view[0], origin), vertex::applyRow(view[1], origin), vertex::applyRow(view[2], origin),
                               1.0 - saturate(powExp2(facing, vertex::kCelestialRimPower))));
    }
};

/// The object-space position at TEXCOORD7 and, at TEXCOORD kColor (none at 0),
/// the vertex colour as it comes: to lead an ActorSetList.
public struct ActorRawPosition<let kColor : int> : IEnvRawUvs
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(v.position());
        if (kColor != 0)
            o.setTexcoord(kColor, v.color0());
    }
};

/// R's leads, then kHalves halves from TEXCOORD kFirst, two to an interpolant,
/// as EnvUvList packs them, over three UV sets: code 0 zeros, 1 + 3k + s
/// transform k on uv s (`worldboss_wanderingDeath`).
public struct ActorSetList<R : IEnvRawUvs, let kFirst : int, let kHalves : int, let kC0 : int, let kC1 : int,
                           let kC2 : int, let kC3 : int, let kC4 : int> : vertex::IGraph
{
    static float2 half(VertexIn v, int code)
    {
        if (code == vertex::kListZero)
            return float2(0.0, 0.0);
        int transform = (code - 1) / 3, uvSet = (code - 1) % 3;
        return uvTransform(transform, uvSet == 0 ? v.texcoord0().xy : (uvSet == 1 ? v.texcoord1().xy : v.texcoord2().xy));
    }

    public static void vertex(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        int codes[5] = { kC0, kC1, kC2, kC3, kC4 };
        [ForceUnroll]
        for (int h = 0; h < kHalves; h += 2)
        {
            float2 first = half(v, vertex::listCode(codes, h)), second = half(v, vertex::listCode(codes, h + 1));
            o.setTexcoord(kFirst + h / 2, float4(first, second));
        }
    }
};

/// `HollowSwarmerSeed_sdr` (SwarmerSeedPose): the actors' raw halves, the raw
/// normal at TEXCOORD11, transform 0 on uv0 and 1 on uv1, the dissolve on
/// TEXCOORD3 [inferred: CBActor 0.x, as the VFX actors']. Then the noise's UV,
/// the fresnel and, at TEXCOORD13.w and 14.x, the noise's place turned about
/// the view axis (a turn every 6.7 seconds, its sense and start from CBActor
/// 58.w [inferred: the seed's own number]), moved by a half and scaled by 0.6.
public struct SwarmerSeedUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vertex::actorRaw(v, o);
        o.setTexcoord3(float4(actor::effectValue(), 0.0, 0.0, 0.0));
        o.setTexcoord11(float4(v.normal().xyz, 0.0));
        o.setTexcoord12(vertex::uvPair(0, v.texcoord0().xy, 1, v.texcoord1().xy));
        float3 p, n;
        SwarmerSeedPose.pose(v, p, n);
        float facing = vfxVertexFacing(draw::world(), p, n);
        float fresnel = vfxFresnelTerm(log2(facing), mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float seed = actor::animSeed();
        float sense = toSigned(ceil(seed - 0.5));
        float angle = ((scene::time() * vertex::kSeedSpinRate) * sense + seed * vertex::kSeedSpinStart) * kPi;
        float sinRot = sin(angle), cosRot = cos(angle);
        float2 place = swarmerSeedPlace(v);
        float2 uv = swarmerSeedUv(v);
        o.setTexcoord13(float4(uv, fresnel, (mad(-sinRot, place.y, cosRot * place.x) + 0.5) * vertex::kSeedPlaceScale));
        o.setTexcoord14(float4((mad(cosRot, place.y, sinRot * place.x) + 0.5) * vertex::kSeedPlaceScale, 0.0, 0.0, 0.0));
    }
};

/// The bounds' (or the material's own box's) corner a direction picks per axis:
/// the high end where @p dir is above 0, else the low.
float3 liquidCorner(float3 dir, float3 boundsMin, float3 boundsMax)
{
    float3 pick = float3(min(max(float(sign(dir.x)), 0.0), 1.0), min(max(float(sign(dir.y)), 0.0), 1.0),
                         min(max(float(sign(dir.z)), 0.0), 1.0));
    return (boundsMax - boundsMin) * pick + boundsMin;
}

/// `prop_def_gbuff_LiquidFill`: the position and uv0 raw, then on TEXCOORD9.x
/// the fill's world height (LiquidFillAtUvs).
public struct LiquidFillUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        LiquidFillAtUvs<8, 0, 9>.vertex(v, o);
    }
};

/// The position raw, uv0 raw at TEXCOORD kUv0 and the raw normal at kNormal
/// (none at 0), then on TEXCOORD kAt.x the fill's world height: from the box's
/// lowest corner as the world sees it, the fill amount of the way to its highest.
public struct LiquidFillAtUvs<let kUv0 : int, let kNormal : int, let kAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord7(v.position());
        if (kUv0 != 0)
            o.setTexcoord(kUv0, float4(v.texcoord0().xy, 0.0, 0.0));
        if (kNormal != 0)
            o.setTexcoord(kNormal, float4(v.normal().xyz, 0.0));
        bool custom = matOn(UseCustomBBox);
        float3 hi = float3(custom ? mat(CustomBBoxXMax) : actor::boundsMax().x, custom ? mat(CustomBBoxYMax) : actor::boundsMax().y,
                           custom ? mat(CustomBBoxZMax) : actor::boundsMax().z);
        float3 lo = float3(custom ? mat(CustomBBoxXMin) : actor::boundsMin().x, custom ? mat(CustomBBoxYMin) : actor::boundsMin().y,
                           custom ? mat(CustomBBoxZMin) : actor::boundsMin().z);
        // World up in the object (the world-to-object rows' z), and down.
        float3 up = draw::worldUpInObject();
        float3 down = float3(mad(up.x, -1.0, 0.0), mad(up.y, -1.0, 0.0), mad(up.z, -1.0, 0.0));
        float4 row = draw::world()[2];
        float3 top = liquidCorner(up, lo, hi), bottom = liquidCorner(down, lo, hi);
        float base = vertex::applyRow(row, bottom);
        float reach = (-row.w - mad(row.z, top.z, mad(row.y, top.y, row.x * top.x))) + base;
        o.setTexcoord(kAt, float4(abs(reach) * mat(LiquidFillAmount) + base, 0.0, 0.0, 0.0));
    }
};

// ---- P32 (fork F1) ----

/// G's halves, then on TEXCOORD kAt.x the skinned vertex's world position's
/// side of the plane in Power Effect Custom Value (its normal, unit length,
/// and w the offset) (`worldboss_treasurebeast_portal`).
public struct ActorPlaneSideUvs<G : vertex::IGraph, let kAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float3x4 world = draw::world();
        float3 p = VfxActorSkinnedSpace.position(v);
        float4 plane = mat(PowerEffectCustomValue);
        float3 worldPos = float3(vertex::applyRow(world[0], p), vertex::applyRow(world[1], p), vertex::applyRow(world[2], p));
        o.setTexcoord(kAt, float4(dot(normalize(plane.xyz), worldPos) + plane.w, 0.0, 0.0, 0.0));
    }
};

/// The actors' raw halves with the appearance's box in world space on
/// TEXCOORD8 (the UV sets one on, as WarlockSummonUvs), the raw normal at
/// TEXCOORD kNormal: to lead an env list.
public struct ActorBoxRaw<let kNormal : int> : IEnvRawUvs
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
#ifdef D4_IO_AT_COLOR1
        float4 color = v.color0();
        o.setColor0(float4(gammaDecode(color.xyz), color.w));
#endif
        float3x4 world = draw::world();
        o.setTexcoord7(v.position());
        o.setTexcoord8(vertex::boxInWorld(world[0], world[1], world[2]));
        o.setTexcoord9(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord1().xy, 0.0, 0.0));
        o.setTexcoord(kNormal, float4(v.normal().xyz, 0.0));
    }
};

/// The brambles (VertexBrambles): G's halves, then at TEXCOORD kAt the vertex
/// colour and at kAt + 1 uv1.y, uv0 and uv2.x, as they come.
public struct BramblesUvs<G : vertex::IGraph, let kAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        o.setTexcoord(kAt, v.color0());
        o.setTexcoord(kAt + 1, float4(v.texcoord1().y, v.texcoord0().xy, v.texcoord2().x));
    }
};

/// G's halves, then at TEXCOORD kAt the pulse's push of the skinned vertex
/// (vertex::pulseOffset).
public struct PulseOffsetUvs<G : vertex::IGraph, let kAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float3 offset = vertex::pulseOffset(v, VfxActorSkinnedSpace.position(v), VfxActorSkinnedSpace.normal(v));
        o.setTexcoord(kAt, float4(offset, 0.0));
    }
};

/// `hatred_monster_opaque_pbr` (VertexHatredMonster): G's halves, then on
/// TEXCOORD17 the swipe's band times the colour's green, to the edge's
/// emission, and the emissive gradient's colour at it (about its mid point),
/// and on TEXCOORD18 the band and the swipe.
public struct HatredMonsterUvs<G : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float4 color = v.color0();
        HatredSwipe hatred = hatredSwipe(color);
        float band = (hatred.b * hatred.a) * hatred.ab2;
        float edge = band * color.y;
        float gradientAt = saturate((mat(EmissiveGradientColorMidPoint) - 0.5) + edge);
        float3 start = mat(EmissiveGradientColorStart).xyz;
        o.setTexcoord17(float4(edge * mat(DissolveEdgeMaskEmissiveMul),
                               (mat(EmissiveGradientColorEnd).xyz - start) * gradientAt + start));
        o.setTexcoord18(float4(band, hatred.swipe, 0.0, 0.0));
    }
};

/// `malignant_tube_vertex_offset_opaque_pbr`: G's halves, then on TEXCOORD16
/// transform 0's UV scrolling with time (by the Malignant Texture Speed, the
/// vertex colour's blue slowing u and quickening v) and its glow (red and
/// inverted blue).
public struct MalignantTubeUvs<G : vertex::IGraph> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float4 color = v.color0();
        float time = scene::time();
        float speed = mat(MalignantTextureSpeed);
        float invBlue = min(max(1.0 - color.z, 0.0), 1.0);
        float2 uv = uvTransform(0, v.texcoord0().xy);
        float uScrolled = ((invBlue * vertex::kTubeRateU) * speed) * time + uv.x;
        float vScrolled = (speed * (min(max(color.z, 0.0), 1.0) * vertex::kTubeRateVSpan + vertex::kTubeRateVFloor)) * time + uv.y;
        float glow = (min(max(color.x, 0.0), 1.0) * vertex::kTubeGlowRedSpan + vertex::kTubeGlowRedFloor) *
                     (invBlue * vertex::kTubeGlowBlueSpan + vertex::kTubeGlowBlueFloor);
        o.setTexcoord16(float4(uScrolled, vScrolled, glow, 0.0));
    }
};

// ---- P32 (fork F2) ----

/// ActorFresnelUvs of the vertex where S puts it (an animation's moved one), at
/// any TEXCOORD up to 21 (`mount_opaque_vfxLayer_dithered`).
public struct ActorFresnelAtUvs<G : vertex::IGraph, S : IVfxActorSpace, F : IVfxVertexFresnel, let kAt : int>
    : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float facing = vfxVertexFacing(S.world(v), S.position(v), S.normal(v));
        o.setTexcoord(kAt, F.value(facing));
    }
};

/// G's halves, then at TEXCOORD kAt F's fresnel (x) masked by texture 201
/// through transform kMask (`IGC_SLA_amalgam_monster_opaque_subsurface_pbr`).
public struct ActorFresnelTexMaskUvs<G : vertex::IGraph, F : IVfxVertexFresnel, let kMask : int, let kAt : int>
    : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        float facing = vfxVertexFacing(draw::world(), VfxActorSkinnedSpace.position(v), VfxActorSkinnedSpace.normal(v));
        float mask = vertex::fresnelMaskMap.SampleLevel(d4Sampler0, uvTransform(kMask, v.texcoord0().xy), 0.0).x;
        o.setTexcoord(kAt, float4(mask * F.value(facing).x, 0.0, 0.0, 0.0));
    }
};

/// The celestial rim's falloff, one minus the facing to the tenth (`mount_hair_celestial`).
public struct ActorFresnelCelestialRim : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(1.0 - saturate(powExp2(facing, vertex::kCelestialRimPower)), 0.0, 0.0, 0.0);
    }
};

/// G's halves, then the vertex colour as it comes at TEXCOORD kAt.
public struct ActorColorAtUvs<G : vertex::IGraph, let kAt : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        G.vertex(v, o);
        o.setTexcoord(kAt, v.color0());
    }
};
