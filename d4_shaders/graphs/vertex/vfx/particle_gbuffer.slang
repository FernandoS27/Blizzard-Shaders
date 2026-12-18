// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The G-buffer particle vertex programs' graphs (V4, fork V, roots/vfx/particle_gbuffer_vs.slang):
// where the record's UV sets, the corner's UV, the flat values and each shader's extras ride.

#include "prelude.slangh"
__include "graphs/vertex/vfx/particle";

/// UV set @p k of the record (TEXCOORD0..7).
[ForceInline]
float2 vfxParticleGBufferUvSet(VertexIn v, int k)
{
    switch (k)
    {
    case 0: return v.texcoord0().xy;
    case 1: return v.texcoord1().xy;
    case 2: return v.texcoord2().xy;
    case 3: return v.texcoord3().xy;
    case 4: return v.texcoord4().xy;
    case 5: return v.texcoord5().xy;
    case 6: return v.texcoord6().xy;
    default: return v.texcoord7().xy;
    }
}

/// What keeps vfxParticleCornerUv's division off zero at the centre.
static const float kParticleCornerEpsilon = 1e-5;

/// The quad's UV at a corner, from the side of the centre its offset @p corner lies on: 0 or 1
/// a lane, v down. The polar forms and the goop read it.
float2 vfxParticleCornerUv(float2 corner)
{
    return float2((corner.x / (abs(corner.x) + kParticleCornerEpsilon)) * 0.5 + 0.5,
                  (-corner.y / (abs(corner.y) + kParticleCornerEpsilon)) * 0.5 + 0.5);
}

/// What follows a G-buffer particle's flat values (from TEXCOORD@p at), off the record @p v and
/// the corner's point @p p in the object's space; and the auxiliary alpha TEXCOORD2.w carries.
public interface IParticleGBufferTail
{
    static float auxAlpha(VertexIn v);
    static void vertex(VertexIn v, float3 p, int at, inout Interpolants o);
}

/// The uber forms: the auxiliary alpha (COLOR1.w), and nothing after the flat values.
public struct VfxParticleTailNone : IParticleGBufferTail
{
    public static float auxAlpha(VertexIn v) { return v.color1().w; }
    public static void vertex(VertexIn v, float3 p, int at, inout Interpolants o) {}
};

/// `particle_pbr`: no auxiliary alpha (1), and the record's second colour in linear (COLOR1).
public struct VfxParticlePbrTail : IParticleGBufferTail
{
    public static float auxAlpha(VertexIn v) { return 1.0; }
    public static void vertex(VertexIn v, float3 p, int at, inout Interpolants o)
    {
        float4 color = v.color1();
        o.setColor1(float4(gammaDecode(color.xyz), color.w));
    }
};

/// The hollow goop's `_proc_particle` forms: the auxiliary alpha (COLOR1.w), and after the flat
/// values the deform's offset by where the object stands (its distance from the world's origin
/// by Shape Deform World Speed) [inferred], with the corner's world point beside it where
/// kWorld is 1 (the puddle).
public struct VfxGoopParticleTail<let kWorld : int> : IParticleGBufferTail
{
    public static float auxAlpha(VertexIn v) { return v.color1().w; }
    public static void vertex(VertexIn v, float3 p, int at, inout Interpolants o)
    {
        float3x4 world = draw::world();
        float offset = length(float3(world[0].w, world[1].w, world[2].w)) * mat(ShapeDeformWorldSpeed);
        float3 worldPos = kWorld != 0 ? float3(vertex::applyRow(world[0], p), vertex::applyRow(world[1], p),
                                               vertex::applyRow(world[2], p))
                                      : float3(0.0, 0.0, 0.0);
        o.setTexcoord(at, float4(offset, worldPos));
    }
};

/// kSets of the record's UV sets two to an interpolant from TEXCOORD7 (an odd one's zw left
/// unwritten), the corner's UV in the next where kPolar is 1, the flat values (TEXCOORD10) in
/// the next, and T's after them.
public struct VfxParticleGBufferUvs<let kSets : int, let kPolar : int, T : IParticleGBufferTail> : IParticleGBufferUvs
{
    public static float auxAlpha(VertexIn v) { return T.auxAlpha(v); }

    public static void vertex(VertexIn v, float2 corner, float3 p, inout Interpolants o)
    {
        for (int j = 0; j < kSets; j += 2)
        {
            float2 first = vfxParticleGBufferUvSet(v, j);
            o.setTexcoord(7 + j / 2, j + 1 < kSets ? float4(first, vfxParticleGBufferUvSet(v, j + 1))
                                                   : vfxParticleHalfPair(first));
        }
        int at = 7 + (kSets + 1) / 2;
        if (kPolar != 0)
        {
            o.setTexcoord(at, float4(vfxParticleCornerUv(corner), 0.0, 0.0));
            at += 1;
        }
        o.setTexcoord(at, v.texcoord10());
        T.vertex(v, p, at + 1, o);
    }
};
