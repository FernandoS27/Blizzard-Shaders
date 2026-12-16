// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P30's actor shaders (fork F) that ActorUvs and the
// env list do not route.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The actors' raw halves and the raw normal at TEXCOORD kNormal, to lead an
/// env list (EnvUvList) of the transforms after them.
public struct ActorRawNormalAt<let kNormal : int> : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        d4ActorRaw(v, o);
        d4SetActorTexcoord(o, kNormal, float4(v.normal().xyz, 0.0));
    }
};

/// `pet_spiritborn_ruler_dissolve`: ActorUvs<11, 11>, the actor's dissolve
/// [inferred: CBActor 0.x, as the VFX actors'] on TEXCOORD3 in place of the
/// fade, and on TEXCOORD18 the cylinder's cap weight (the skinned normal's
/// component along the projection axis, squared) and whether the vertex sits
/// above the height cutoff (z over the bounds' half height, to 0..1).
public struct RulerDissolveUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        ActorUvs<11, 11>.vertex(v, o);
        o.setTexcoord3(float4(gActor[0].x, 0.0, 0.0, 0.0));
        float3x4 skin = d4BlendBones(gBones, v.blendIndices(), v.blendWeight());
        float3 p = mul(skin, v.position());
        float3 n = mul((float3x3)skin, v.normal().xyz);
        float axis = mat(CylindricalUVProjectionDirection);
        float along = axis == 0.0 ? n.z : (axis == 1.0 ? n.y : (axis == 2.0 ? n.x : n.z));
        float halfHeight = (d4BoundsMax().z - d4BoundsMin().z) * 0.5;
        o.setTexcoord18(float4(along * along, ceil(((p.z / halfHeight) * 0.5 + 0.5) - mat(HeightCutoff)), 0.0, 0.0));
    }
};

/// `hero_opaque_cloth_twitch`: ActorUvs<10, 12>, then the eye's twitch on
/// TEXCOORD17 (ActorTwitchUvs, its mask through transform 11).
public struct ClothTwitchUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        ActorTwitchUvs<ActorUvs<10, 12>, 11, 17>.vertex(v, o);
    }
};

/// G's halves, then the eye's twitch on TEXCOORD kAt. Texture 109 through
/// transform kMask holds the twitch's mask (x) and its direction (yz, about
/// 0.5); the mask seeds a hash and offsets the jitter's phase. Transform 2's
/// UV, moved by the twitch, rides in yz, the mask's sign in x.
public struct ActorTwitchUvs<G : ID4VertexGraph, let kMask : int, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float2 uv0 = v.texcoord0().xy;
        float2 maskUv = d4UvTransform(kMask, uv0);
        float mask = worldDyeMask.SampleLevel(d4Sampler1, maskUv, 0.0).x;
        float2 dir = worldDyeMask.SampleLevel(d4Sampler0, maskUv, 0.0).yz - 0.5;
        float t = d4Time() * mat(EyeballTwitchSpeed);
        float hash = d4Hash(mask);
        float phase = mask + t * 2.0;
        float hi = (min(max(sin(phase), -1.0), 1.0) + 1.0) * 0.075000003 + 0.150000006;
        float lo = (min(max(cos(phase), -1.0), 1.0) + 1.0) * 0.075000003 + -0.300000012;
        float jitterU = min(max(sin((min(max(mask * 2.0, 0.0), 1.0) + 2.0) * t), lo), hi);
        float jitterV = min(max(cos((t * 4.0) * hash), lo), hi);
        float cosFast = cos(t * 150.0), sinFast = sin(t * 150.0);
        float drift = (min(max(cos(mask * t), -1.0), 1.0) + 1.0) * 0.0599999987 + -0.0599999987;
        float swing = 0.0399999991 - min(max(phase, 0.0), 2.0) * asfloat(0x3BF5C28Eu);
        float jitterFrac = abs(jitterU) / hi;
        float2 uv = d4UvTransform(2, uv0);
        d4SetActorTexcoord(o, kAt, float4(float(sign(mask)),
                                          (uv.x - ((dir.x * 0.0799999982) * drift) * jitterFrac) +
                                              (swing * jitterU + cosFast * 0.000150000007) * mat(EyeballTwitchScale),
                                          (uv.y - ((dir.y * -0.0799999982) * drift) * jitterFrac) +
                                              (swing * jitterV + (cosFast + sinFast) * 0.000150000007) * mat(EyeballTwitchScale),
                                          0.0));
    }
};

/// G's halves, then at TEXCOORD kAt F's fresnel of the skinned vertex, as the
/// VFX actors take it (vfxVertexFacing).
public struct ActorFresnelUvs<G : ID4VertexGraph, F : IVfxVertexFresnel, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float facing = vfxVertexFacing(d4World(), VfxActorSkinnedSpace.position(v), VfxActorSkinnedSpace.normal(v));
        d4SetActorTexcoord(o, kAt, F.value(facing));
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
public struct CelestialOriginUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3x4 world = d4World();
        float4x4 view = d4View();
        float3 origin = float3(world[0].w, world[1].w, world[2].w);
        float facing = vfxVertexFacing(world, VfxActorSkinnedSpace.position(v), VfxActorSkinnedSpace.normal(v));
        o.setTexcoord18(float4(d4ApplyRow(view[0], origin), d4ApplyRow(view[1], origin), d4ApplyRow(view[2], origin),
                               1.0 - saturate(d4Pow(facing, 0.100000001))));
    }
};

/// The object-space position at TEXCOORD7 and, at TEXCOORD kColor (none at 0),
/// the vertex colour as it comes: to lead an ActorSetList.
public struct ActorRawPosition<let kColor : int> : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(v.position());
        if (kColor != 0)
            d4SetListTexcoord(o, kColor, v.color0());
    }
};

/// R's leads, then kHalves halves from TEXCOORD kFirst, two to an interpolant,
/// as EnvUvList packs them, over three UV sets: code 0 zeros, 1 + 3k + s
/// transform k on uv s (`worldboss_wanderingDeath`).
public struct ActorSetList<R : IEnvRawUvs, let kFirst : int, let kHalves : int, let kC0 : int, let kC1 : int,
                           let kC2 : int, let kC3 : int, let kC4 : int> : ID4VertexGraph
{
    static float2 half(D4VertexIn v, int code)
    {
        if (code == 0)
            return float2(0.0, 0.0);
        int transform = (code - 1) / 3, uvSet = (code - 1) % 3;
        return d4UvTransform(transform, uvSet == 0 ? v.texcoord0().xy : (uvSet == 1 ? v.texcoord1().xy : v.texcoord2().xy));
    }

    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        R.raw(v, o);
        int codes[5] = { kC0, kC1, kC2, kC3, kC4 };
        [ForceUnroll]
        for (int h = 0; h < kHalves; h += 2)
        {
            int codeA = (codes[h / 5] >> (6 * (h % 5))) & 63;
            int codeB = (codes[(h + 1) / 5] >> (6 * ((h + 1) % 5))) & 63;
            d4SetListTexcoord(o, kFirst + h / 2, float4(half(v, codeA), half(v, codeB)));
        }
    }
};

/// `HollowSwarmerSeed_sdr` (SwarmerSeedPose): the actors' raw halves, the raw
/// normal at TEXCOORD11, transform 0 on uv0 and 1 on uv1, the dissolve on
/// TEXCOORD3 [inferred: CBActor 0.x, as the VFX actors']. Then the noise's UV,
/// the fresnel and, at TEXCOORD13.w and 14.x, the noise's place turned about
/// the view axis (a turn every 6.7 seconds, its sense and start from CBActor
/// 58.w [inferred: the seed's own number]), moved by a half and scaled by 0.6.
public struct SwarmerSeedUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        d4ActorRaw(v, o);
        o.setTexcoord3(float4(gActor[0].x, 0.0, 0.0, 0.0));
        o.setTexcoord11(float4(v.normal().xyz, 0.0));
        o.setTexcoord12(float4(d4UvTransform(0, v.texcoord0().xy), d4UvTransform(1, v.texcoord1().xy)));
        float3 p, n;
        SwarmerSeedPose.pose(v, p, n);
        float facing = vfxVertexFacing(d4World(), p, n);
        float fresnel = vfxFresnelTerm(log2(facing), mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float seed = gActor[58].w;
        float sense = ceil(seed - 0.5) * 2.0 - 1.0;
        float angle = ((d4Time() * 0.300000012) * sense + seed * 12.0) * kD4Pi;
        float sinRot = sin(angle), cosRot = cos(angle);
        float2 place = swarmerSeedPlace(v);
        float2 uv = swarmerSeedUv(v);
        o.setTexcoord13(float4(uv, fresnel, (mad(-sinRot, place.y, cosRot * place.x) + 0.5) * 0.600000024));
        o.setTexcoord14(float4((mad(cosRot, place.y, sinRot * place.x) + 0.5) * 0.600000024, 0.0, 0.0, 0.0));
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
public struct LiquidFillUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        LiquidFillAtUvs<8, 0, 9>.vertex(v, o);
    }
};

/// The position raw, uv0 raw at TEXCOORD kUv0 and the raw normal at kNormal
/// (none at 0), then on TEXCOORD kAt.x the fill's world height: from the box's
/// lowest corner as the world sees it, the fill amount of the way to its highest.
public struct LiquidFillAtUvs<let kUv0 : int, let kNormal : int, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        o.setTexcoord7(v.position());
        if (kUv0 != 0)
            d4SetListTexcoord(o, kUv0, float4(v.texcoord0().xy, 0.0, 0.0));
        if (kNormal != 0)
            d4SetListTexcoord(o, kNormal, float4(v.normal().xyz, 0.0));
        bool custom = mat(UseCustomBBox) > 0.5;
        float3 hi = float3(custom ? mat(CustomBBoxXMax) : d4BoundsMax().x, custom ? mat(CustomBBoxYMax) : d4BoundsMax().y,
                           custom ? mat(CustomBBoxZMax) : d4BoundsMax().z);
        float3 lo = float3(custom ? mat(CustomBBoxXMin) : d4BoundsMin().x, custom ? mat(CustomBBoxYMin) : d4BoundsMin().y,
                           custom ? mat(CustomBBoxZMin) : d4BoundsMin().z);
        // World up in the object (the world-to-object rows' z), and down.
        float3 up = float3(gCommon[52].z, gCommon[53].z, gCommon[54].z);
        float3 down = float3(mad(up.x, -1.0, 0.0), mad(up.y, -1.0, 0.0), mad(up.z, -1.0, 0.0));
        float4 row = d4World()[2];
        float3 top = liquidCorner(up, lo, hi), bottom = liquidCorner(down, lo, hi);
        float base = d4ApplyRow(row, bottom);
        float reach = (-row.w - mad(row.z, top.z, mad(row.y, top.y, row.x * top.x))) + base;
        d4SetListTexcoord(o, kAt, float4(abs(reach) * mat(LiquidFillAmount) + base, 0.0, 0.0, 0.0));
    }
};

// ---- P32 (fork F1) ----

/// G's halves, then on TEXCOORD kAt.x the skinned vertex's world position's
/// side of the plane in Power Effect Custom Value (its normal, unit length,
/// and w the offset) (`worldboss_treasurebeast_portal`).
public struct ActorPlaneSideUvs<G : ID4VertexGraph, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3x4 world = d4World();
        float3 p = VfxActorSkinnedSpace.position(v);
        float4 plane = mat(PowerEffectCustomValue);
        float3 worldPos = float3(d4ApplyRow(world[0], p), d4ApplyRow(world[1], p), d4ApplyRow(world[2], p));
        d4SetActorTexcoord(o, kAt, float4(dot(normalize(plane.xyz), worldPos) + plane.w, 0.0, 0.0, 0.0));
    }
};

/// The actors' raw halves with the appearance's box in world space on
/// TEXCOORD8 (the UV sets one on, as WarlockSummonUvs), the raw normal at
/// TEXCOORD kNormal: to lead an env list.
public struct ActorBoxRaw<let kNormal : int> : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
#ifdef D4_IO_AT_COLOR1
        float4 color = v.color0();
        o.setColor0(float4(d4GammaDecode(color.xyz), color.w));
#endif
        float3x4 world = d4World();
        o.setTexcoord7(v.position());
        o.setTexcoord8(d4BoxInWorld(world[0], world[1], world[2]));
        o.setTexcoord9(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord10(float4(v.texcoord1().xy, 0.0, 0.0));
        d4SetActorTexcoord(o, kNormal, float4(v.normal().xyz, 0.0));
    }
};

/// The brambles (VertexBrambles): G's halves, then at TEXCOORD kAt the vertex
/// colour and at kAt + 1 uv1.y, uv0 and uv2.x, as they come.
public struct BramblesUvs<G : ID4VertexGraph, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        d4SetListTexcoord(o, kAt, v.color0());
        d4SetListTexcoord(o, kAt + 1, float4(v.texcoord1().y, v.texcoord0().xy, v.texcoord2().x));
    }
};

/// G's halves, then at TEXCOORD kAt the pulse's push of the skinned vertex
/// (d4PulseOffset).
public struct PulseOffsetUvs<G : ID4VertexGraph, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3 offset = d4PulseOffset(v, VfxActorSkinnedSpace.position(v), VfxActorSkinnedSpace.normal(v));
        d4SetActorTexcoord(o, kAt, float4(offset, 0.0));
    }
};

/// `hatred_monster_opaque_pbr` (VertexHatredMonster): G's halves, then on
/// TEXCOORD17 the swipe's band times the colour's green, to the edge's
/// emission, and the emissive gradient's colour at it (about its mid point),
/// and on TEXCOORD18 the band and the swipe.
public struct HatredMonsterUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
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
public struct MalignantTubeUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float4 color = v.color0();
        float t = d4Time();
        float speed = mat(MalignantTextureSpeed);
        float invBlue = min(max(1.0 - color.z, 0.0), 1.0);
        float2 uv = d4UvTransform(0, v.texcoord0().xy);
        float uScrolled = ((invBlue * 0.100000001) * speed) * t + uv.x;
        float vScrolled = (speed * (min(max(color.z, 0.0), 1.0) * 0.150000006 + 0.0500000007)) * t + uv.y;
        float glow = (min(max(color.x, 0.0), 1.0) * 0.800000012 + 0.200000003) * (invBlue * 0.600000024 + 0.400000006);
        o.setTexcoord16(float4(uScrolled, vScrolled, glow, 0.0));
    }
};

// ---- P32 (fork F2) ----

/// ActorFresnelUvs of the vertex where S puts it (an animation's moved one), at
/// any TEXCOORD up to 21 (`mount_opaque_vfxLayer_dithered`).
public struct ActorFresnelAtUvs<G : ID4VertexGraph, S : IVfxActorSpace, F : IVfxVertexFresnel, let kAt : int>
    : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float facing = vfxVertexFacing(S.world(v), S.position(v), S.normal(v));
        d4SetListTexcoord(o, kAt, F.value(facing));
    }
};

/// G's halves, then at TEXCOORD kAt F's fresnel (x) masked by texture 201
/// through transform kMask (`IGC_SLA_amalgam_monster_opaque_subsurface_pbr`).
public struct ActorFresnelTexMaskUvs<G : ID4VertexGraph, F : IVfxVertexFresnel, let kMask : int, let kAt : int>
    : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float facing = vfxVertexFacing(d4World(), VfxActorSkinnedSpace.position(v), VfxActorSkinnedSpace.normal(v));
        float mask = tex201.SampleLevel(d4Sampler0, d4UvTransform(kMask, v.texcoord0().xy), 0.0).x;
        d4SetListTexcoord(o, kAt, float4(mask * F.value(facing).x, 0.0, 0.0, 0.0));
    }
};

/// The celestial rim's falloff, one minus the facing to the tenth (`mount_hair_celestial`).
public struct ActorFresnelCelestialRim : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(1.0 - saturate(d4Pow(facing, 0.100000001)), 0.0, 0.0, 0.0);
    }
};

/// G's halves, then the vertex colour as it comes at TEXCOORD kAt.
public struct ActorColorAtUvs<G : ID4VertexGraph, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        d4SetListTexcoord(o, kAt, v.color0());
    }
};
