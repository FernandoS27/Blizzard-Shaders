// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The wind noise vertex animation of the `_vertanim_noise` graph, shared by the
// props, the hollow, VFX and IGC shaders built on it (P25, fork F), and their
// UV routings; the poses of the unskinned root (roots/object/object_pose_vs):
// the VFX simulation baked to textures and the sub-objects turned by them.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// Texture 43 [inferred from its reads]: the sub-objects' moves.
#ifdef D4_VK_BINDINGS
#define D4_POSE_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_POSE_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex43
#define D4_T_tex43 t0
#endif
D4_POSE_ROLE(43)

/// What the noise takes as the tangent when the material moves along it: the
/// skinned one (this frame's or last frame's palette), or the stream's where
/// the object has no bones.
public interface IWindNoiseFrame
{
    static float3 tangent(D4VertexIn v, bool last);
}

public struct WindNoiseSkinned : IWindNoiseFrame
{
    public static float3 tangent(D4VertexIn v, bool last)
    {
        float3x4 skin;
        if (last)
            skin = d4BlendBones(gTemporalBones, v.blendIndices(), v.blendWeight());
        else
            skin = d4BlendBones(gBones, v.blendIndices(), v.blendWeight());
        return mul((float3x3)skin, v.tangent().xyz);
    }
};

public struct WindNoiseRest : IWindNoiseFrame
{
    public static float3 tangent(D4VertexIn v, bool last) { return v.tangent().xyz; }
};

/// Transform @p transform on the UV set a `zSwitch UVsets` value picks: 0 uv0, 1 uv1, any other none.
[ForceInline]
float2 windNoiseUv(D4VertexIn v, float set, int transform)
{
    return set == 0.0 ? d4UvTransform(transform, v.texcoord0().xy)
         : set == 1.0 ? d4UvTransform(transform, v.texcoord1().xy)
                      : float2(0.0, 0.0);
}

/// The `_vertanim_noise` graph's wind. Two noises (texture 100 through
/// transform kNoise4, 99 through kNoise3) multiplied, with contrast, move the
/// vertex between a low and a high offset, masked by texture 108 (through
/// kMask). Both sit a reach either side of the material's offset (World X..Z,
/// carried from the world into the object unless zSwitch Actor Offset Space is
/// 1) pushed downwind; the reach runs along the move direction: (1) the
/// tangent, (2) the vertex colour, (0 and any other) the normal. "Clamp Min to
/// 0" puts the low end at the vertex itself.
public struct VertexWindNoise<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int> : ID4VertexAnim
{
    public static void displace(D4VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3x3 toObject = d4WorldToObject();
        float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
        offset = mat(ZSwitchActorOffsetSpace) == 1.0 ? offset : mul(toObject, offset);
        float2 wind = normalize(mul(toObject, d4WorldWind()) + 0.00999999978).xy * mat(WindDirectionOffsetMetersVertexAnim);
        float3 centre = float3(offset.xy + wind, offset.z);

        float mode = mat(VertexMoveDirection);
        float3 dir = mode == 0.0   ? normal
                     : mode == 1.0 ? F.tangent(v, last)
                     : mode == 2.0 ? v.color0().xyz * 2.0 - 1.0
                                   : normal;
        float3 reach = dir * mat(VertexNormalOffsetIntensityVertexAnimation);
        float3 low = mat(VertexNormalClampMinTo0VertexAnim) > 0.5 ? float3(0.0, 0.0, 0.0) : centre - reach;

        float noise = saturate((tex100.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x *
                                mat(NoiseMultiplyContrastFactorVertexAnimation)) *
                               tex99.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x);
        float mask = tex108.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask1), kMask), 0.0).x;
        position = (((centre + reach) - low) * noise + low) * mask + position;
    }
};

/// The wind, then the pulse (VertexPulse) on the moved vertex: the props' and
/// the hollow shaders'.
public struct VertexWindNoisePulse<F : IWindNoiseFrame, let kNoise4 : int, let kNoise3 : int, let kMask : int>
    : ID4VertexAnim
{
    public static void displace(D4VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        VertexWindNoise<F, kNoise4, kNoise3, kMask>.displace(v, last, position, normal);
        VertexPulse.displace(v, last, position, normal);
    }
};

[ForceInline]
void windNoiseSetTexcoord(inout D4Interpolants o, int index, float4 value)
{
    switch (index)
    {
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

/// Pair @p pair of a packed list: the uv1 pairs sit at the set bits of @p uv1At,
/// the k-th of them taking the transform in bits 5k.. of @p uv1Of; the others
/// take the uv0 transforms in order.
[ForceInline]
float2 windNoisePair(D4VertexIn v, int pair, int uv1At, int uv1Of)
{
    int before = int(countbits(uint(uv1At) & ((1u << uint(pair)) - 1u)));
    if (((uv1At >> pair) & 1) != 0)
        return d4UvTransform((uv1Of >> (5 * before)) & 31, v.texcoord1().xy);
    return d4UvTransform(pair - before, v.texcoord0().xy);
}

/// @p count pairs, two to an interpolant from TEXCOORD @p first (an odd count's last lanes 0).
[ForceInline]
void windNoisePairs(D4VertexIn v, inout D4Interpolants o, int first, int count, int uv1At, int uv1Of)
{
    for (int j = 0; j < count; j += 2)
    {
        float2 second = j + 1 < count ? windNoisePair(v, j + 1, uv1At, uv1Of) : float2(0.0, 0.0);
        windNoiseSetTexcoord(o, first + j / 2, float4(windNoisePair(v, j, uv1At, uv1Of), second));
    }
}

/// What a noise routing writes before its pairs.
public interface IWindNoiseRaw
{
    static void raw(D4VertexIn v, inout D4Interpolants o);
}

/// The props and IGC: the vertex colour in linear on COLOR0 where the program
/// carries it (the root's fade then on COLOR1), uv0 at TEXCOORD7.
public struct WindNoiseUv0Raw : IWindNoiseRaw
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
#ifdef D4_IO_AT_COLOR1
        float4 c = v.color0();
        o.setColor0(float4(d4GammaDecode(c.xyz), c.w));
#endif
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
    }
};

/// The radial dissolves: as WindNoiseUv0Raw, and the object's origin (the
/// dissolve's centre) at TEXCOORD13.
public struct WindNoiseUv0OriginRaw : IWindNoiseRaw
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        WindNoiseUv0Raw.raw(v, o);
        o.setTexcoord13(float4(ObjectOrigin.origin(v), 0.0));
    }
};

/// The hollow shaders: the actors' raw halves and the raw normal at TEXCOORD10.
public struct WindNoiseActorRaw : IWindNoiseRaw
{
    public static void raw(D4VertexIn v, inout D4Interpolants o)
    {
        d4ActorRaw(v, o);
        o.setTexcoord10(float4(v.normal().xyz, 0.0));
    }
};

/// The noise shaders' sets: R's raw halves, then kCount pairs from TEXCOORD
/// kFirst, packed as windNoisePair reads kUv1At and kUv1Of.
public struct WindNoiseUvs<R : IWindNoiseRaw, let kFirst : int, let kCount : int, let kUv1At : int, let kUv1Of : int>
    : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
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
public struct VfxWindNoiseUvs<A : ID4VertexAnim, let kCount : int, let kUv1At : int, let kUv1Of : int> : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        vfxSetColor(v, o);
        VfxActorSkinnedSpace.raw(v, o);
        windNoisePairs(v, o, 8, kCount, kUv1At, kUv1Of);
        float3x4 skin = d4BlendBones(gBones, v.blendIndices(), v.blendWeight());
        float3 p = mul(skin, v.position());
        float3 n = mul((float3x3)skin, v.normal().xyz);
        A.displace(v, false, p, n);
        windNoiseSetTexcoord(o, 8 + (kCount + 1) / 2,
                             VfxFresnelColorAlphaEmissive.value(vfxVertexFacing(d4World(), p, n)));
    }
};

/// `vfx_actor_gBuffer_simulation_lit_pbr`: a simulation baked to textures, a
/// vertex a column (uv0.x), a frame a run of rows from uv0.y. Texture 11 holds
/// the position across vertAnim_min..vertAnim_scale and, in w, the normal (two
/// 5-bit halves of a 10-bit value, an equal-area map), both yxz; texture 13 the
/// step to the next frame (×2−1, times vertAnim_scale), which takes last
/// frame's position back. The tangent is the object's x.
public struct VfxSimulationPose : ID4ObjectPose
{
    /// The first row of the frame at @p time, over CBAppearance 6.w [inferred:
    /// the frames]; this frame's time is 6.x, last frame's 7.x [inferred: 0..1].
    static float frameAt(float time) { return floor(gAppearance[6].w * time); }
    static float frames() { return gAppearance[6].w + kD4FloatEpsilon; }
    static float2 uv(D4VertexIn v)
    {
        return float2(v.texcoord0().x, frameAt(gAppearance[6].x) / frames() + v.texcoord0().y);
    }

    public static void pose(D4VertexIn v, out float3 position, out float3 normal)
    {
        float4 s = tex11.SampleLevel(d4Sampler0, uv(v), 0.0);
        float range = mat(VertAnimScale) - mat(VertAnimMin);
        position = float3(range * s.y + mat(VertAnimMin), range * s.x + mat(VertAnimMin), range * s.z + mat(VertAnimMin));
        float high = floor(s.w * 31.96875);
        float2 f = float2(high, s.w * 1023.0 - high * 32.0) * 0.129032254 - 2.0;
        float d = dot(f, f);
        float k = sqrt(1.0 - d * 0.25);
        normal = clamp(float3(k * f.x, f.y * k, 1.0 - d * 0.5), -1.0, 1.0).yxz;
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix)
    {
        return d4TangentOut(float3(normalMatrix[0].x, normalMatrix[1].x, normalMatrix[2].x), 1.0);
    }

    public override static float3 lastPosition(D4VertexIn v, float3 position)
    {
        float3 step = tex13.SampleLevel(d4Sampler0, uv(v), 0.0).xyz * 2.0 - 1.0;
        float back = (frameAt(gAppearance[6].x) - frameAt(gAppearance[7].x)) / frames();
        return (step * mat(VertAnimScale)) * back + position;
    }
};

/// The simulation's vertex half: the vertex colour in linear, and the
/// fresnel's colour (x) and emissive (y) terms at TEXCOORD8, from the simulated
/// position and the mesh's own normal.
public struct VfxSimulationUvs : ID4VertexGraph
{
    public static void vertex(D4VertexIn v, inout D4Interpolants o)
    {
        vfxSetColor(v, o);
        float3 p, n;
        VfxSimulationPose.pose(v, p, n);
        float l = log2(vfxVertexFacing(d4World(), p, v.normal().xyz));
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
public struct SubObjectPose : ID4ObjectPose
{
    static float2 uv(D4VertexIn v) { return float2(v.texcoord1().x, gAppearance[6].x + v.texcoord1().y); }

    /// The turn: the quaternion's vector part in xyz, its scalar in w.
    static float4 turn(D4VertexIn v)
    {
        float4 q = normalize(tex45.SampleLevel(d4Sampler0, uv(v), 0.0) * 2.0 - 1.0);
        return float4(q.y, q.x, q.z, q.w);
    }

    /// How far @p vec moves when @p quat turns it about the origin.
    static float3 delta(float4 quat, float3 vec) { return cross(quat.xyz, cross(quat.xyz, vec) + quat.w * vec) * 2.0; }

    public static void pose(D4VertexIn v, out float3 position, out float3 normal)
    {
        float4 q = turn(v);
        float3 pos = v.position().xyz;
        float3 local = (pos - mat(BBOXMin)) - (mat(BBOXMax) - mat(BBOXMin)) * v.color0().yxz;
        float3 move = tex43.SampleLevel(d4Sampler0, uv(v), 0.0).yxz * (mat(BBOXMax1) - mat(BBOXMin1));
        position = ((mat(BBOXMin1) + pos) + move) + delta(q, local);
        float3 restNormal = v.normal().xyz;
        normal = normalize(delta(q, restNormal) + restNormal);
    }

    public static float4 tangent(D4VertexIn v, float3x3 normalMatrix)
    {
        float3 t = v.tangent().xyz;
        return d4TangentOut(mul(normalMatrix, normalize(delta(turn(v), t) + t)), v.tangent().w);
    }

};
