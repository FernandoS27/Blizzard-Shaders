// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX ubers' vertex halves (P24, fork D): the linear vertex colour, the
// dissolve value on TEXCOORD3, the material's UV transforms two to an
// interpolant from TEXCOORD8 and, on the actor forms, the fresnel the pixel
// half reads from the vertex. The rigid actors go on instanced_vs, the skinned
// ones on object_vs, the ropes and trails on vfx_rope_vs.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The interpolants by index for the loops below. The case list (and its default) is
/// these programs' own: where dxc keeps a loop rolled, the switch stays in the program.
[ForceInline]
void vfxSetTexcoord(inout Interpolants o, int index, float4 value)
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
    default: o.setTexcoord17(value); break;
    }
}

[ForceInline]
void vfxSetColor(VertexIn v, inout Interpolants o)
{
    float4 color = v.color0();
    o.setColor0(float4(gammaDecode(color.xyz), color.w));
}

/// Camera's world position [inferred: row 48 of CBStatic; the eye the fresnel looks from].
float3 vfxEyePosition() { return gStatic[48].xyz; }

/// 1 - N·V of a vertex, folded for a double-sided draw: both in view space, from the
/// world rows @p world, the object-space point @p position and normal @p normal.
float vfxVertexFacing(float3x4 world, float3 position, float3 normal)
{
    float3 toEye = (-float3(world[0].w, world[1].w, world[2].w) - mul((float3x3)world, position)) + vfxEyePosition();
    float3x3 view = (float3x3)scene::view();
    float3 eyeDir = normalize(normalize(mul(view, toEye)));
    float3 viewNormal = normalize(mul(view, mul((float3x3)world, normal)));
    float nDotV = dot(eyeDir, viewNormal);
    return (1.0 - nDotV) - (abs(nDotV) - nDotV) * (mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0);
}

float vfxFresnelTerm(float logFacing, float power, float slope, float inverse)
{
    float fresnel = saturate(exp2(logFacing * power) * slope);
    return invertBy(fresnel, inverse);
}

/// What the actor forms pass of the fresnel: the emissive's (x) or, `_alphatest`,
/// the alpha's (x) and the emissive's (y).
public interface IVfxVertexFresnel
{
    static float4 value(float facing);
}

public struct VfxFresnelEmissive : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(vfxFresnelTerm(log2(facing), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive),
                                     mat(FresnelInverseEmissive)), 0.0, 0.0, 0.0);
    }
};

public struct VfxFresnelAlphaEmissive : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        float logFacing = log2(facing);
        return float4(vfxFresnelTerm(logFacing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse)),
                      vfxFresnelTerm(logFacing, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive),
                                     mat(FresnelInverseEmissive)), 0.0, 0.0);
    }
};

/// `_vertexAnim`'s: the emissive's (x) and the alpha's (y).
public struct VfxFresnelEmissiveAlpha : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        float logFacing = log2(facing);
        return float4(vfxFresnelTerm(logFacing, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive),
                                     mat(FresnelInverseEmissive)),
                      vfxFresnelTerm(logFacing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse)), 0.0, 0.0);
    }
};

/// The unique forms': the colour's (x), the emissive's (y) and the alpha's (z).
public struct VfxFresnelColorEmissiveAlpha : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        float logFacing = log2(facing);
        return float4(vfxFresnelTerm(logFacing, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor)),
                      vfxFresnelTerm(logFacing, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive),
                                     mat(FresnelInverseEmissive)),
                      vfxFresnelTerm(logFacing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse)), 0.0);
    }
};

/// A form that passes no fresnel.
public struct VfxFresnelNone : IVfxVertexFresnel
{
    public static float4 value(float facing) { return float4(0.0, 0.0, 0.0, 0.0); }
};

/// Where an actor form's vertex sits: its world rows, its object-space point and
/// normal (as the root moved them), and the raw values it passes on.
public interface IVfxActorSpace
{
    static float3x4 world(VertexIn v);
    static float3 position(VertexIn v);
    static float3 normal(VertexIn v);
    static void raw(VertexIn v, inout Interpolants o);
}

/// A rigid effect, drawn from the instance stream: the dissolve value at TEXCOORD17.z,
/// the effect's values (graphs/vfx_actor.slang's VfxActorVertex) at TEXCOORD16.
public struct VfxActorInstance : IVfxActorSpace
{
    public static float3x4 world(VertexIn v) { return float3x4(v.texcoord5(), v.texcoord6(), v.texcoord7()); }
    public static float3 position(VertexIn v) { return v.position().xyz; }
    public static float3 normal(VertexIn v) { return v.normal().xyz; }
    public static void raw(VertexIn v, inout Interpolants o)
    {
        o.setTexcoord3(float4(v.texcoord17().z, 0.0, 0.0, 0.0));
        o.setTexcoord7(v.texcoord16());
    }
};

/// A skinned effect: the actor's dissolve value [inferred: row 0's x of CBActor].
public struct VfxActorSkinnedSpace : IVfxActorSpace
{
    public static float3x4 world(VertexIn v) { return draw::world(); }
    public static float3 position(VertexIn v)
    {
        return mul(vertex::blendBones(gBones, v.blendIndices(), v.blendWeight()), v.position());
    }
    public static float3 normal(VertexIn v)
    {
        return mul((float3x3)vertex::blendBones(gBones, v.blendIndices(), v.blendWeight()), v.normal().xyz);
    }
    public static void raw(VertexIn v, inout Interpolants o) { o.setTexcoord3(float4(gActor[0].x, 0.0, 0.0, 0.0)); }
};

/// An unskinned effect (roots/object/object_pose_vs): the stream's rest pose, the skinned
/// one's dissolve value.
public struct VfxActorRestSpace : IVfxActorSpace
{
    public static float3x4 world(VertexIn v) { return draw::world(); }
    public static float3 position(VertexIn v) { return v.position().xyz; }
    public static float3 normal(VertexIn v) { return v.normal().xyz; }
    public static void raw(VertexIn v, inout Interpolants o) { VfxActorSkinnedSpace.raw(v, o); }
};

/// S's vertex as the vertex animation A moves it this frame.
public struct VfxActorMovedSpace<S : IVfxActorSpace, A : vertex::IAnim> : IVfxActorSpace
{
    public static float3x4 world(VertexIn v) { return S.world(v); }
    public static float3 position(VertexIn v)
    {
        float3 p = S.position(v), n = S.normal(v);
        A.displace(v, false, p, n);
        return p;
    }
    public static float3 normal(VertexIn v)
    {
        float3 p = S.position(v), n = S.normal(v);
        A.displace(v, false, p, n);
        return n;
    }
    public static void raw(VertexIn v, inout Interpolants o) { S.raw(v, o); }
};

/// The actor forms' pair j of kCount transforms on uv0, the shape's (kCount - 3) repeated
/// on uv1 after the colour mask's (kCount - 2).
float2 vfxActorPair(int j, int count, float2 uv0, float2 uv1)
{
    if (j == count - 1)
        return uvTransform(count - 3, uv1);
    return uvTransform(j == count ? count - 1 : j, uv0);
}

/// `vfx_actor_*_uber_lit_pbr_{pbrTex,alphatest,dissolveEdge}`: the transforms' pairs,
/// then the fresnel in the interpolant after them.
public struct VfxActorUvs<S : IVfxActorSpace, F : IVfxVertexFresnel, let kCount : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        S.raw(v, o);
        float2 uv0 = v.texcoord0().xy, uv1 = v.texcoord1().xy;
        for (int j = 0; j <= kCount; j += 2)
        {
            float2 second = j + 1 <= kCount ? vfxActorPair(j + 1, kCount, uv0, uv1) : float2(0.0, 0.0);
            vfxSetTexcoord(o, 8 + j / 2, float4(vfxActorPair(j, kCount, uv0, uv1), second));
        }
        float facing = vfxVertexFacing(S.world(v), S.position(v), S.normal(v));
        o.setTexcoord(8 + (kCount + 2) / 2, F.value(facing));
    }
};

/// Row 25's x and y of CBOther [inferred: the rope's length in V, and how far it has
/// scrolled]: a per-meter set's V.
float vfxRopePerMeterV(float v) { return (1.0 - gOther[25].x * (1.0 - v)) - gOther[25].y; }

/// Pair code c: transform c >> 1 on uv0, its V per meter where c & 1.
float2 vfxRopePair(VertexIn v, int code)
{
    float2 uv = v.texcoord0().xy;
    float2 perMeter = float2(uv.x, vfxRopePerMeterV(uv.y));
    return uvTransform(code >> 1, (code & 1) != 0 ? perMeter : uv);
}

/// `vfx_ropeOrTrail_*`: the dissolve value from COLOR1.w, the effect's values from
/// TEXCOORD1, then kCount pairs in the order the permutation's program packs them:
/// pair j's code is nibble j % 7 of kPairs0 (pairs 0..6), kPairs7 or kPairs14.
public struct VfxRopeUvs<let kCount : int, let kPairs0 : int, let kPairs7 : int, let kPairs14 : int> : vertex::IGraph
{
    static int code(int j)
    {
        int packed = j < 7 ? kPairs0
                   : j < 14 ? kPairs7
                   : kPairs14;
        return (packed >> (4 * (j % 7))) & 15;
    }

    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        o.setTexcoord3(float4(v.color1().w, 0.0, 0.0, 0.0));
        o.setTexcoord7(v.texcoord1());
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? vfxRopePair(v, code(j + 1)) : float2(0.0, 0.0);
            vfxSetTexcoord(o, 8 + j / 2, float4(vfxRopePair(v, code(j)), second));
        }
    }
};

/// The actor forms whose program packs its pairs out of VfxActorUvs's order: kCount pairs
/// as windNoisePair reads kUv1At and kUv1Of (graphs/vertex/noise_vanim.slang), then the
/// fresnel in the interpolant after them.
public struct VfxActorListUvs<S : IVfxActorSpace, F : IVfxVertexFresnel, let kCount : int, let kUv1At : int,
                              let kUv1Of : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        S.raw(v, o);
        windNoisePairs(v, o, 8, kCount, kUv1At, kUv1Of);
        float facing = vfxVertexFacing(S.world(v), S.position(v), S.normal(v));
        o.setTexcoord(8 + (kCount + 1) / 2, F.value(facing));
    }
};

/// Pair j of a form that packs transform j as its pair j: on uv1 at the set bits of @p uv1.
[ForceInline]
float2 vfxIndexedPair(VertexIn v, int j, int uv1)
{
    return uvTransform(j, ((uv1 >> j) & 1) != 0 ? v.texcoord1().xy : v.texcoord0().xy);
}

/// `sorc_hydra`, the simple and the unique forms: kCount pairs from TEXCOORD kFirst, as
/// vfxIndexedPair reads kUv1, then the fresnel in the interpolant after them.
public struct VfxActorIndexedUvs<S : IVfxActorSpace, F : IVfxVertexFresnel, let kFirst : int, let kCount : int,
                                 let kUv1 : int> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        S.raw(v, o);
        for (int j = 0; j < kCount; j += 2)
        {
            float2 second = j + 1 < kCount ? vfxIndexedPair(v, j + 1, kUv1) : float2(0.0, 0.0);
            vfxSetTexcoord(o, kFirst + j / 2, float4(vfxIndexedPair(v, j, kUv1), second));
        }
        float facing = vfxVertexFacing(S.world(v), S.position(v), S.normal(v));
        o.setTexcoord(kFirst + (kCount + 1) / 2, F.value(facing));
    }
};

/// `vfx_hollow_goop_liquid_rope`: the dissolve value from COLOR1.w, uv0 raw at TEXCOORD7, and
/// TEXCOORD1 as it comes at TEXCOORD8.
public struct VfxGoopRopeUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        o.setTexcoord3(float4(v.color1().w, 0.0, 0.0, 0.0));
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        o.setTexcoord8(v.texcoord1());
    }
};
