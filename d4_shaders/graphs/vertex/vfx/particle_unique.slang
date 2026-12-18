// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unique and flipbook particles' vertex graphs (V5 round 2, fork U, roots/vfx/particle_vs.slang
// and roots/vfx/particle_unfogged_vs.slang): the candle's, the rain's and the old lit flipbook's
// UV sets with no fresnel; the flipbook blend's sets, its frames and the next frame's UV; the lit
// flipbooks' light in front under the dimming lights.

#include "prelude.slangh"
__include "graphs/vertex/vfx/particle_variants";

/// The forms with no auxiliary alpha (1) and nothing after the flat values: the candle, the rain.
public struct VfxParticleTailNoAux : IParticleGBufferTail
{
    public static float auxAlpha(VertexIn v) { return 1.0; }
    public static void vertex(VertexIn v, float3 p, int at, inout Interpolants o) {}
};

/// kSets of the record's UV sets two to an interpolant from TEXCOORD7, then the flat values and
/// T's after them; no fresnel. T's auxiliary alpha.
public struct VfxParticleSetsUvsWith<let kSets : int, T : IParticleGBufferTail> : IParticleUvs
{
    public static float auxAlpha(VertexIn v) { return T.auxAlpha(v); }

    public static void vertex(VertexIn v, float fresnel, inout Interpolants o)
    {
        VfxParticleGBufferUvs<kSets, 0, T>.vertex(v, v.position().xy, float3(0.0, 0.0, 0.0), o);
    }
};

namespace diablo4::particle
{
/// The UV of the flipbook's next frame, where @p uv reads the frame the record holds
/// (TEXCOORD12.x): the frame after it in the sheet (draw::flipbookFrameSize, a frame's U and V),
/// wrapped past the last (draw::flipbookFrameCount) where the flipbook loops, else held on it.
public float2 nextFrameUv(VertexIn v, float2 uv)
{
    uint frame = uint(floor(v.texcoord12().x));
    uint count = uint(round(draw::flipbookFrameCount()));
    float2 size = draw::flipbookFrameSize();
    uint columns = uint(1.0 / size.x);
    uint column = frame % columns;
    uint row = frame / columns;
    uint next = draw::flipbookLoops() > 0.5 ? (frame + 1u) % count : min(frame + 1u, count - 1u);
    int dColumn = int(next % columns - column);
    int dRow = int(next / columns - row);
    return float2(float(dColumn) * size.x + uv.x, float(dRow) * size.y + uv.y);
}
} // namespace diablo4::particle

/// The flipbook blend: kSets of the record's UV sets two to an interpolant from TEXCOORD7, the
/// record's flipbook frames (TEXCOORD12.xy) in the next, set kFlipSet's UV in the next frame in
/// the one after, then the flat values; no fresnel. The auxiliary alpha is COLOR1.w.
public struct VfxParticleFlipbookUvs<let kSets : int, let kFlipSet : int> : IParticleUvs
{
    public static float auxAlpha(VertexIn v) { return v.color1().w; }

    public static void vertex(VertexIn v, float fresnel, inout Interpolants o)
    {
        for (int j = 0; j < kSets; j += 2)
        {
            float2 first = particle::uvSet(v, j);
            o.setTexcoord(7 + j / 2, j + 1 < kSets ? float4(first, particle::uvSet(v, j + 1)) : vfxParticleHalfPair(first));
        }
        int at = 7 + (kSets + 1) / 2;
        o.setTexcoord(at, vfxParticleHalfPair(v.texcoord12().xy));
        o.setTexcoord(at + 1, vfxParticleHalfPair(particle::nextFrameUv(v, particle::uvSet(v, kFlipSet))));
        o.setTexcoord(at + 2, v.texcoord10());
    }
};

/// The lit flipbooks: the light in front (TEXCOORD4) under the dimming lights, and the fog volume
/// (TEXCOORD5); nothing through the particle. VfxParticleLitFront's, dimmed; where kSoft, its
/// local lights always soft (vertexlight::particleLightingSoft, the flipbook blend's).
public struct VfxParticleLitFrontDimmed<let kSoft : bool> : IParticleLight
{
    public static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o)
    {
        float4 front = float4(1.0, 1.0, 1.0, 1.0);
        [branch]
        if (appearance::particleLit() > 0.5)
            front = kSoft ? vertexlight::particleLightingSoft<true>(v.texcoord9().xyz, viewNormal).front
                          : vertexlight::particleLighting<true>(v.texcoord9().xyz, viewNormal).front;
        o.setTexcoord4(front);
        o.setTexcoord5(vertexlight::froxelFog(viewPos, clip));
    }
};
