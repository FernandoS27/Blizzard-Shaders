// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P30's env_basic shaders (fork E). Most differ only in
// which UV goes where through which transform, so one graph takes the routing
// as a list of codes (tools/d4_shaders_cfg.py writes them from a readable
// list); the animated ones add their step on the roots' animated forms.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

[ForceInline]
void d4SetListTexcoord(inout D4Interpolants o, int index, float4 value)
{
    switch (index)
    {
    case 7: o.setTexcoord7(value); break;
    case 8: o.setTexcoord8(value); break;
    case 9: o.setTexcoord9(value); break;
    case 10: o.setTexcoord10(value); break;
    case 11: o.setTexcoord11(value); break;
    case 12: o.setTexcoord12(value); break;
    case 13: o.setTexcoord13(value); break;
    case 14: o.setTexcoord14(value); break;
    case 15: o.setTexcoord15(value); break;
    case 16: o.setTexcoord16(value); break;
    case 17: o.setTexcoord17(value); break;
    case 18: o.setTexcoord18(value); break;
    case 19: o.setTexcoord19(value); break;
    case 20: o.setTexcoord20(value); break;
    default: o.setTexcoord21(value); break;
    }
}

/// A half's code: 0 zeros, 1 uv0, 2 uv1, 11 uv2 and 12 uv3 as they are,
/// 16 + 2k + s transform k on UV set s.
[ForceInline]
float2 d4ListHalf(D4VertexIn v, int code)
{
    if (code >= 16)
        return d4UvTransform((code - 16) >> 1, (code & 1) != 0 ? v.texcoord1().xy : v.texcoord0().xy);
    if (code == 1)
        return v.texcoord0().xy;
    if (code == 2)
        return v.texcoord1().xy;
    if (code == 11)
        return v.texcoord2().xy;
    if (code == 12)
        return v.texcoord3().xy;
    return float2(0.0, 0.0);
}

/// An interpolant's value: a whole one where its first code is 4..15 (the
/// object-space position, the instance's TEXCOORD16, the raw normal, the
/// appearance's box in world space from the instance's or the object's rows,
/// the flicker seed from either's origin), else its two halves.
[ForceInline]
float4 d4ListValue(D4VertexIn v, int firstCode, int secondCode)
{
    switch (firstCode)
    {
    case 4: return v.position();
    case 5: return v.texcoord16();
    case 6: return float4(v.normal().xyz, 0.0);
    case 7: return d4BoxInWorld(v.texcoord5(), v.texcoord6(), v.texcoord7());
    case 8:
    {
        float3x4 world = d4World();
        return d4BoxInWorld(world[0], world[1], world[2]);
    }
    case 9: return float4(dot(InstanceOrigin.origin(v), float3(1.0, 1.0, 1.0)), 0.0, 0.0, 0.0);
    case 10: return float4(dot(ObjectOrigin.origin(v), float3(1.0, 1.0, 1.0)), 0.0, 0.0, 0.0);
    default: return float4(d4ListHalf(v, firstCode), d4ListHalf(v, secondCode));
    }
}

/// R's leads, then kHalves halves from TEXCOORD kFirst, two to an interpolant,
/// their codes six bits each, five to an int (code 3 leaves the interpolant
/// to the animation's graph).
public struct EnvUvList<R : IEnvRawUvs, let kFirst : int, let kHalves : int, let kC0 : int, let kC1 : int, let kC2 : int,
                        let kC3 : int, let kC4 : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        R.raw(v, o);
        int codes[5] = { kC0, kC1, kC2, kC3, kC4 };
        [ForceUnroll]
        for (int halfAt = 0; halfAt < kHalves; halfAt += 2)
        {
            int firstCode = (codes[halfAt / 5] >> (6 * (halfAt % 5))) & 63;
            int secondCode = (codes[(halfAt + 1) / 5] >> (6 * ((halfAt + 1) % 5))) & 63;
            if (firstCode != 3)
                d4SetListTexcoord(o, kFirst + halfAt / 2, d4ListValue(v, firstCode, secondCode));
        }
    }
};

/// The vertex colour in linear on COLOR0 (the root's fade then on COLOR1).
public struct RawLinearColor : IEnvRawUvs
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        float4 color = v.color0();
        o.setColor0(float4(d4GammaDecode(color.xyz), color.w));
    }
};

/// The hatred dissolve's world permutation (`prop_def_gbuff_hatred_dissolve_world`):
/// G's sets, then at TEXCOORD kAt a number in [0, 1) hashed from the object's
/// position at the variation's scale (Layered2VariationUvs hashes the
/// instance's so), and the flicker.
public struct HatredWorldUvs<G : ID4VertexGraph, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3x4 world = d4World();
        float3 cell = frac(float3(world[0].w, world[1].w, world[2].w) * mat(EnvWorldSpaceVariationScale));
        float sum = dot(cell, float3(1.0, 1.0, 1.0));
        d4SetListTexcoord(o, kAt, float4(d4Hash(sum), d4HatredFlicker(), 0.0));
    }
};

// ---- P31 (fork E) -----------------------------------------------------------------------

/// `prop_def_gbuff_basic_vertAnim_vat_rigid_body_dynamic_lilith_arena`: G's
/// sets, then at TEXCOORD14 the object's height at half its z scale up its
/// origin, and the rest vertex's height in the world.
public struct LilithArenaUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float4 up = d4World()[2];
        d4SetListTexcoord(o, 14, float4(up.w + mad(up.z, 0.5, 0.0), d4ApplyRow(up, v.position().xyz), 0.0, 0.0));
    }
};

/// `scene_def_gbuff_basic_vertAnim_worldpivotswing`: G's sets, then
/// PivotSwingUvs's TEXCOORD10 (the swung height, the pivot's depth).
public struct PivotSwingListUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3 p = v.position().xyz;
        D4PivotSwing swing = d4PivotSwing(v, p);
        o.setTexcoord10(float4(swing.position(p).z, -swing.shift, 0.0, 0.0));
    }
};

/// `scene_def_gbuff_hatred`: G's sets, then at TEXCOORD10 the emissive's
/// multiplier and its flicker, each blended from near the player to
/// EnvEmissiveMultiplier2Distance away: two sines at two speeds, the instance's
/// position offsetting one, at the near and the distanced rate.
public struct HatredFlickerUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        HatredFlickerAtUvs<G, 10>.vertex(v, o);
    }
};

/// HatredFlickerUvs's two at TEXCOORD kAt (the permutation without the magnet's
/// sets writes them at 9).
public struct HatredFlickerAtUvs<G : ID4VertexGraph, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3 origin = InstanceOrigin.origin(v);
        float offset = dot(origin, float3(1.0, 1.0, 1.0)) * mat(EnvFlickerPositionalOffsetMult);
        float far = d4Time() * mat(EnvFlickerDistancedSpeedFinalMult), close = d4Time() * mat(EnvFlickerSpeedFinalMult);
        float flickerFar = (sin(mat(EnvFlickerSpeed2) * far + offset) + sin(mat(EnvFlickerSpeed) * far)) * 0.25 + 0.5;
        float flickerClose = (sin(mat(EnvFlickerSpeed2) * close + offset) + sin(mat(EnvFlickerSpeed) * close)) * 0.25 + 0.5;
        float away = saturate(d4EnvLength(origin - d4PlayerPosition()) / mat(EnvEmissiveMultiplier2Distance));
        float glow = (mat(EnvEmissiveMultiplier2) - mat(EnvEmissiveMultiplier)) * away + mat(EnvEmissiveMultiplier);
        d4SetListTexcoord(o, kAt, float4(glow, away * (flickerFar - flickerClose) + flickerClose, 0.0, 0.0));
    }
};

/// G's sets, the root's normal turned to face the other way (`IGC_genericMote`).
public struct FlippedNormalUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        o.setTexcoord1(float4(-o.texcoord1().xyz, 0.0));
    }
};

/// `prop_def_gbuff_basic_vertanim_noise_dissolve`: RawPosition's sets, then uv0
/// at TEXCOORD8 (the noise pairs follow from TEXCOORD9).
public struct WindNoisePositionRaw : IWindNoiseRaw
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        RawPosition.raw(v, o);
        o.setTexcoord8(float4(v.texcoord0().xy, 0.0, 0.0));
    }
};

/// G's sets, then the actor's dissolve [inferred: CBActor 0.x, as the VFX
/// actors'] on TEXCOORD3 in place of the fade.
public struct VfxDissolveUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        o.setTexcoord3(float4(gActor[0].x, 0.0, 0.0, 0.0));
    }
};

/// `IGC_actor_blood_gBuffer_vertexAnim_lit_VAT3`: G's sets, then at TEXCOORD8
/// texture 17 (the VAT's colour) where VatLookupPose's lookup sits.
public struct VatLookupColorUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        o.setTexcoord8(worldDye.SampleLevel(d4Sampler0, VatLookupPose.lookup(v), 0.0));
    }
};

// ---- P32 (fork E1) ----------------------------------------------------------------------

/// `prop_def_gbuff_basic_masking_local_height`: G's sets, then at TEXCOORD9 a
/// smoothstep of the skinned vertex's height across the band EnvLocalHeightWidth
/// either side of the centre, the other way round unless EnvInvert.
public struct LocalHeightMaskUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float z = mul(d4BlendBones(gBones, v.blendIndices(), v.blendWeight()), v.position()).z;
        float width = mat(EnvLocalHeightWidth);
        float band = saturate(((width + z) - mat(EnvLocalHeightCenter)) / (width * 2.0));
        float eased = d4SmoothCurve(band);
        d4SetListTexcoord(o, 9, float4(mat(EnvInvert) > 0.5 ? eased : 1.0 - eased, 0.0, 0.0, 0.0));
    }
};

/// `scene_def_gbuff_blenddir_uvscale`: BasicUvScaleUvs's sets, then transform 3
/// on the scaled uv0 at TEXCOORD9.
public struct BlendDirUvScaleUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        BasicUvScaleUvs.vertex(v, o);
        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        float3 scale = float3(sqrt(row0.x * row0.x + row1.x * row1.x + row2.x * row2.x),
                              sqrt(row0.y * row0.y + row1.y * row1.y + row2.y * row2.y),
                              sqrt(row0.z * row0.z + row1.z * row1.z + row2.z * row2.z));
        float3 t = v.tangent().xyz;
        float2 uv0 = v.texcoord0().xy * float2(d4DominantScale(t, scale),
                                               d4DominantScale(cross(v.normal().xyz, t), scale));
        o.setTexcoord9(float4(d4UvTransform(3, uv0), 0.0, 0.0));
    }
};

/// The palette bone a rigid vertex takes at full weight, its index through a
/// float as d4BlendBones's.
[ForceInline]
float3x4 d4RigidBone(float4 palette[384], uint index)
{
    int at = int(float(index)) * 3;
    return float3x4(palette[at], palette[at + 1], palette[at + 2]);
}

/// `scene_def_gbuff_basic_to_emissive_mult_mask_skinned`: one bone (BLENDINDICES.x)
/// at full weight, on this frame's palette and last frame's.
public struct RigidBonePose : ID4ObjectPose
{
    public static void pose(D4VertexIn v, out float3 position, out float3 normal)
    {
        float3x4 bone = d4RigidBone(gBones, v.blendIndices().x);
        position = mul(bone, v.position());
        normal = mul((float3x3)bone, v.normal().xyz);
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix)
    {
        float3x4 bone = d4RigidBone(gBones, v.blendIndices().x);
        return d4TangentOut(mul(normalMatrix, mul((float3x3)bone, v.tangent().xyz)), v.tangent().w);
    }

    public override static float3 lastPosition(D4VertexIn v, float3 position)
    {
        return mul(d4RigidBone(gTemporalBones, v.blendIndices().x), v.position());
    }
};

/// `procgen_firechain_opaque`: G's sets, then at TEXCOORD11 the skinned vertex's
/// world height, and the square of its skinned normal along the cylinder's axis
/// (Cylindrical UV Projection Direction: 0 z, 1 y, 2 x, else z).
public struct CylinderAxisUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3x4 skin = d4BlendBones(gBones, v.blendIndices(), v.blendWeight());
        float3 n = mul((float3x3)skin, v.normal().xyz);
        float direction = mat(CylindricalUVProjectionDirection);
        float axis = direction == 0.0 ? n.z : direction == 1.0 ? n.y : direction == 2.0 ? n.x : n.z;
        d4SetListTexcoord(o, 11, float4(d4ApplyRow(d4World()[2], mul(skin, v.position())), axis * axis, 0.0, 0.0));
    }
};

/// d4HatredFlicker about @p origin.
float2 d4HatredFlickerAt(float3 origin)
{
    float now = d4Time();
    float far = now * mat(EnvFlickerDistancedSpeedFinalMult);
    float near = now * mat(EnvFlickerSpeedFinalMult);
    float offset = dot(origin, float3(1.0, 1.0, 1.0)) * mat(EnvFlickerPositionalOffsetMult);
    float farWaves = (sin(mat(EnvFlickerSpeed) * far) + sin(offset + mat(EnvFlickerSpeed2) * far)) * 0.25 + 0.5;
    float nearWaves = (sin(mat(EnvFlickerSpeed) * near) + sin(mat(EnvFlickerSpeed2) * near + offset)) * 0.25 + 0.5;
    float distance = saturate(d4EnvLength(origin - d4PlayerPosition()) / mat(EnvEmissiveMultiplier2Distance));
    return float2(lerp(mat(EnvEmissiveMultiplier), mat(EnvEmissiveMultiplier2), distance),
                  lerp(nearWaves, farWaves, distance));
}

/// HatredWorldUvs on a scene piece (`scene_def_gbuff_hatred_dissolve_world`): the
/// hash and the flicker about the instance's origin.
public struct HatredWorldInstanceUvs<G : ID4VertexGraph, let kAt : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3 origin = InstanceOrigin.origin(v);
        float3 cell = frac(origin * mat(EnvWorldSpaceVariationScale));
        float sum = dot(cell, float3(1.0, 1.0, 1.0));
        d4SetListTexcoord(o, kAt, float4(d4Hash(sum), d4HatredFlickerAt(origin), 0.0));
    }
};

/// One layer of `prop_def_gbuff_heraldry` [inferred: a CBActor row each, x its
/// facing (below zero mirrored), y an offset, zw a rotation's cos and sin], on
/// its transform's uv.
[ForceInline]
float2 d4HeraldryLayer(float4 row, float2 uv)
{
    float offsetX = uv.x - (1.0 - abs(row.x));
    float offsetY = (uv.y * 2.0 + -1.5) + row.y;
    float turnedX = row.z * offsetX - row.w * offsetY;
    return float2(row.x >= 0.0 ? turnedX + 0.5 : 0.5 - turnedX, (row.z * offsetY + 0.5) + row.w * offsetX);
}

/// `prop_def_gbuff_heraldry`: G's sets, then five layers at TEXCOORD13-15,
/// CBActor 66, 65, 64, 63 and 67 on transforms 0, 10, 7, 2 and 5.
public struct HeraldryUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float2 uv = v.texcoord0().xy;
        o.setTexcoord13(float4(d4HeraldryLayer(gActor[66], d4UvTransform(0, uv)),
                               d4HeraldryLayer(gActor[65], d4UvTransform(10, uv))));
        o.setTexcoord14(float4(d4HeraldryLayer(gActor[64], d4UvTransform(7, uv)),
                               d4HeraldryLayer(gActor[63], d4UvTransform(2, uv))));
        o.setTexcoord15(float4(d4HeraldryLayer(gActor[67], d4UvTransform(5, uv)), 0.0, 0.0));
    }
};

/// `prop_def_gbuff_basic_vertanim_pulse_proximity`: G's sets, then at
/// TEXCOORD10 one less a smoothstep of the nearer of the player (CBStatic 11)
/// and CBStatic 12 [inferred: a second point, a unit up], from Player Proximity
/// 1 Distance to 0 Distance; measured at the pulsed vertex, or at the object's
/// origin unless zSwitch Vertex Proximity.
public struct PulseProximityUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        float3x4 skin = d4BlendBones(gBones, v.blendIndices(), v.blendWeight());
        float3 p = mul(skin, v.position());
        float3 n = mul((float3x3)skin, v.normal().xyz);
        VertexPulse.displace(v, false, p, n);
        float3x4 world = d4World();
        float3 at = mat(ZSwitchVertexProximity) > 0.5
                        ? float3(d4ApplyRow(world[0], p), d4ApplyRow(world[1], p), d4ApplyRow(world[2], p))
                        : float3(world[0].w, world[1].w, world[2].w);
        float3 point2 = gStatic[12].xyz;
        float3 toPoint2 = float3(at.xy - point2.xy, (-1.0 - point2.z) + at.z);
        float3 toPlayer = at - gStatic[11].xyz;
        float near = min(sqrt((toPlayer.x * toPlayer.x + toPlayer.y * toPlayer.y) + toPlayer.z * toPlayer.z),
                         sqrt((toPoint2.x * toPoint2.x + toPoint2.y * toPoint2.y) + toPoint2.z * toPoint2.z));
        float fade = saturate((near - mat(PlayerProximity1Distance)) /
                              (mat(PlayerProximity0Distance) - mat(PlayerProximity1Distance)));
        o.setTexcoord10(float4(1.0 - saturate(d4SmoothCurve(fade)), 0.0, 0.0, 0.0));
    }
};

/// `IGC_BLB_FX_neyrelle_sleeve_vertAnim_vat_soft_body_gbuff_dissolve_doublesided`:
/// G's sets, then at TEXCOORD13 texture 17 (the VAT's colour) at the soft
/// body's texel.
public struct VatSoftColorUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        o.setTexcoord13(worldDye.SampleLevel(d4Sampler0, d4VatFrames(v, d4AppearanceAge()).uvA, 0.0));
    }
};

// ---- P32 (fork E2) ----------------------------------------------------------------------

/// `igc_prop_def_gbuff_basic_ws_vertex_noise_vat`: G's sets, then at TEXCOORD10
/// texture 17 (the VAT's colour) blended between the soft body's two frames.
public struct VatSoftColorBlendUvs<G : ID4VertexGraph> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        G.vertex(v, o);
        D4VatFrames frames = d4VatFrames(v, d4AppearanceAge());
        float4 colorA = worldDye.SampleLevel(d4Sampler0, frames.uvA, 0.0);
        o.setTexcoord10((worldDye.SampleLevel(d4Sampler0, frames.uvB, 0.0) - colorA) * frames.t + colorA);
    }
};

/// `scene_def_gbuff_screenSpace_emissive_uvscale`: transforms 0, 1 and 3 to 6 on
/// BasicUvScaleUvs's scaled uv0, transforms 1 and 2 on uv1 at TEXCOORD8.
public struct ScreenSpaceUvScaleUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        float4 row0 = v.texcoord5(), row1 = v.texcoord6(), row2 = v.texcoord7();
        float3 scale = float3(sqrt(row0.x * row0.x + row1.x * row1.x + row2.x * row2.x),
                              sqrt(row0.y * row0.y + row1.y * row1.y + row2.y * row2.y),
                              sqrt(row0.z * row0.z + row1.z * row1.z + row2.z * row2.z));
        float3 t = v.tangent().xyz;
        float2 uv0 = v.texcoord0().xy * float2(d4DominantScale(t, scale),
                                               d4DominantScale(cross(v.normal().xyz, t), scale));
        float2 uv1 = v.texcoord1().xy;
        o.setTexcoord7(float4(d4UvTransform(0, uv0), d4UvTransform(1, uv0)));
        o.setTexcoord8(float4(d4UvTransform(1, uv1), d4UvTransform(2, uv1)));
        o.setTexcoord9(float4(d4UvTransform(3, uv0), d4UvTransform(4, uv0)));
        o.setTexcoord10(float4(d4UvTransform(5, uv0), d4UvTransform(6, uv0)));
    }
};
