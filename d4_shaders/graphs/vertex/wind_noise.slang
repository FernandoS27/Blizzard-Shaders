// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The wind noise vertex animation of the `_vertanim_noise` graph, shared by the
// props, the hollow, VFX and IGC shaders built on it (P25, fork F), and their
// UV routings; the poses of the unskinned root (roots/object/object_pose_vs):
// the VFX simulation baked to textures and the sub-objects turned by them.

#include "prelude.slangh"

public struct WindNoiseSkinned : IWindNoiseFrame
{
    public static float3 tangent(VertexIn v, bool last)
    {
        float3x4 skin;
        if (last)
            skin = vertex::blendBones(gTemporalBones, v.blendIndices(), v.blendWeight());
        else
            skin = vertex::blendBones(gBones, v.blendIndices(), v.blendWeight());
        return mul((float3x3)skin, v.tangent().xyz);
    }
};

public struct WindNoiseRest : IWindNoiseFrame
{
    public static float3 tangent(VertexIn v, bool last) { return v.tangent().xyz; }
};

/// The wind, then the pulse (VertexPulse) on the moved vertex: the props' and
/// the hollow shaders'.
public struct VertexWindNoisePulse<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int>
    : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        VertexWindNoise<F, kNoise4, kNoise3, kMask>.displace(v, last, position, normal);
        VertexPulse.displace(v, last, position, normal);
    }
};

/// The props and IGC: the vertex colour in linear on COLOR0 where the program
/// carries it (the root's fade then on COLOR1), uv0 at TEXCOORD7.
public struct WindNoiseUv0Raw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
#ifdef D4_IO_AT_COLOR1
        float4 color = v.color0();
        o.setColor0(float4(gammaDecode(color.xyz), color.w));
#endif
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
    }
};

/// The radial dissolves: as WindNoiseUv0Raw, and the object's origin (the
/// dissolve's centre) at TEXCOORD13.
public struct WindNoiseUv0OriginRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        WindNoiseUv0Raw.raw(v, o);
        o.setTexcoord13(float4(ObjectOrigin.origin(v), 0.0));
    }
};

/// The hollow shaders: the actors' raw halves and the raw normal at TEXCOORD10.
public struct WindNoiseActorRaw : IWindNoiseRaw
{
    public static void raw(VertexIn v, inout Interpolants o)
    {
        vertex::actorRaw(v, o);
        o.setTexcoord10(float4(v.normal().xyz, 0.0));
    }
};

/// The noise shaders' sets: R's raw halves, then kCount pairs from TEXCOORD
/// kFirst, packed as windNoisePair reads kUv1At and kUv1Of.
public struct WindNoiseUvs<R : IWindNoiseRaw, let kFirst : int, let kCount : int, let kUv1At : int, let kUv1Of : int>
    : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        R.raw(v, o);
        windNoisePairs(v, o, kFirst, kCount, kUv1At, kUv1Of);
    }
};

/// `vfx_actor_gbuffer_uber_lit_pbr_vertexAnim_skinEnabled`'s fresnel: the
/// colour's (x and y), the alpha's (z) and the emissive's (w).
public struct VfxFresnelColorAlphaEmissive : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        float l = log2(facing);
        float color = vfxFresnelTerm(l, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor));
        return float4(color, color, vfxFresnelTerm(l, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse)),
                      vfxFresnelTerm(l, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive),
                                     mat(FresnelInverseEmissive)));
    }
};

/// `vfx_actor_gbuffer_uber_lit_pbr_vertexAnim_skinEnabled`: the skinned VFX
/// actor's raw halves, kCount pairs from TEXCOORD8, then the fresnel of the
/// vertex as A moved it.
public struct VfxWindNoiseUvs<A : vertex::IAnim, let kCount : int, let kUv1At : int, let kUv1Of : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        VfxActorSkinnedSpace.raw(v, o);
        windNoisePairs(v, o, 8, kCount, kUv1At, kUv1Of);
        float3x4 skin = vertex::blendBones(gBones, v.blendIndices(), v.blendWeight());
        float3 p = mul(skin, v.position());
        float3 n = mul((float3x3)skin, v.normal().xyz);
        A.displace(v, false, p, n);
        o.setTexcoord(8 + (kCount + 1) / 2,
                             VfxFresnelColorAlphaEmissive.value(vfxVertexFacing(draw::world(), p, n)));
    }
};

/// The simulation's vertex half: the vertex colour in linear, and the
/// fresnel's colour (x) and emissive (y) terms at TEXCOORD8, from the simulated
/// position and the mesh's own normal.
public struct VfxSimulationUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        float3 p, n;
        VfxSimulationPose.pose(v, p, n);
        float l = log2(vfxVertexFacing(draw::world(), p, v.normal().xyz));
        o.setTexcoord8(float4(vfxFresnelTerm(l, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor)),
                              vfxFresnelTerm(l, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive),
                                             mat(FresnelInverseEmissive)),
                              0.0, 0.0));
    }
};

/// `prop_def_gbuff_layered_2_mask_blend_subobject`: each piece turns about its
/// pivot and moves, read at uv1 (x its column, y its row, on from CBAppearance
/// 6.x [inferred: the animation's row]): texture 45 its turn (a quaternion,
/// ×2−1), texture 43 its move across BBOX Min1..Max1. The pivot is the vertex
/// colour across BBOX Min..Max. The textures and the colour hold yxz.
public struct SubObjectPose : vertex::IObjectPose
{
    static float2 uv(VertexIn v) { return float2(v.texcoord1().x, appearance::animTime() + v.texcoord1().y); }

    /// The turn: the quaternion's vector part in xyz, its scalar in w.
    static float4 turn(VertexIn v)
    {
        float4 q = normalize(toSigned(vertex::pieceTurnMap.SampleLevel(d4Sampler0, uv(v), 0.0)));
        return float4(q.y, q.x, q.z, q.w);
    }

    /// How far @p vec moves when @p quat turns it about the origin.
    static float3 delta(float4 quat, float3 vec) { return cross(quat.xyz, cross(quat.xyz, vec) + quat.w * vec) * 2.0; }

    public static void pose(VertexIn v, out float3 position, out float3 normal)
    {
        float4 q = turn(v);
        float3 pos = v.position().xyz;
        float3 local = (pos - mat(BBOXMin)) - (mat(BBOXMax) - mat(BBOXMin)) * v.color0().yxz;
        float3 move = vertex::pieceMoveMap.SampleLevel(d4Sampler0, uv(v), 0.0).yxz * (mat(BBOXMax1) - mat(BBOXMin1));
        position = ((mat(BBOXMin1) + pos) + move) + delta(q, local);
        float3 restNormal = v.normal().xyz;
        normal = normalize(delta(q, restNormal) + restNormal);
    }

    public static float4 tangent(VertexIn v, float3x3 normalMatrix)
    {
        float3 t = v.tangent().xyz;
        return vertex::tangentOut(mul(normalMatrix, normalize(delta(turn(v), t) + t)), v.tangent().w);
    }

};
