// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_water_golem`'s vertex half (V5 round 4, layer 22): the skinned body risen along a
// direction by two noises, weighted by uv1 and the vertex colour, and the halves its pixel
// graph (graphs/water/golem.slang) reads.

#include "prelude.slangh"
__include "graphs/vertex/actor/motion";
__include "graphs/vertex/vfx/actor_blend_moved";
__include "graphs/vertex/water_noise";

namespace diablo4::vertex
{
/// The rise's weight: uv1's u three times over [inferred: the golem's body mask].
static const float kGolemRiseGain = 3.0;
} // namespace diablo4::vertex

/// The golem's rise: VertexNoiseDirectional's push (texture 100 through transform 2, 99
/// through 1), weighted by uv1's u (three times) by the vertex colour's blue and alpha.
public struct VertexGolemNoise : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float4 color = v.color0();
        float source = mat(VertAnimNoiseSource);
        float2 uv = mad(v.texcoord1().xy, float(source == NoiseUv.Second),
                        mad(actor::boundsCylinderUv(v.position()), float(source == NoiseUv.BoundsCylinder),
                            v.texcoord0().xy * float(source == NoiseUv.First)));
        float noise = saturate((vertex::noise4Map.SampleLevel(d4Sampler0, uvTransform(2, uv), 0.0).x *
                                mat(VertAnimNoiseContrastFactor)) *
                               vertex::noise3Map.SampleLevel(d4Sampler0, uvTransform(1, uv), 0.0).x);
        float amount = (mat(VertAnimNoiseMax) - mat(VertAnimNoiseMin)) * noise + mat(VertAnimNoiseMin);
        float mode = mat(VertAnimNoiseDirection);
        float3 dir = mode == NoiseDirection.Position ? position
                   : mode == NoiseDirection.Normal ? normal
                   : mode == NoiseDirection.VertexColor ? mad(color.xyz, 2.0, -1.0)
                   : mode == NoiseDirection.Material ? float3(mat(VertAnimNoiseDirectionX), mat(VertAnimNoiseDirectionY),
                                                              mat(VertAnimNoiseDirectionZ))
                   : normal;
        dir = dir + vertex::kDirectionNudge;
        float weight = ((v.texcoord1().x * vertex::kGolemRiseGain) * color.z) * color.w;
        position = ((dir * weight) * rsqrt(dot(dir, dir))) * amount + position;
    }
};

/// The fresnel with no inversion: FresnelPower and FresnelSlope's, saturated (x).
public struct WaterFresnelUninverted : IVfxVertexFresnel
{
    public static float4 value(float facing)
    {
        return float4(saturate(exp2(log2(facing) * mat(FresnelPower)) * mat(FresnelSlope)), 0.0, 0.0, 0.0);
    }
};

/// The golem's halves: the linear vertex colour; the stream's point, uv0 and uv1 (7, 8, 9) and
/// normal (11); uv0 through transforms 0 to 7 (12 to 15); the vertex colour as it comes (16);
/// F's fresnel of the point A moved, its normal unbent (17).
public struct WaterGolemUvs<A : vertex::IAnim, F : IVfxVertexFresnel> : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        WaterPositionUv01Raw.raw(v, o);
        o.setTexcoord11(float4(v.normal().xyz, 0.0));
        float2 uv0 = v.texcoord0().xy;
        o.setTexcoord12(float4(uvTransform(0, uv0), uvTransform(1, uv0)));
        o.setTexcoord13(float4(uvTransform(2, uv0), uvTransform(3, uv0)));
        o.setTexcoord14(float4(uvTransform(4, uv0), uvTransform(5, uv0)));
        o.setTexcoord15(float4(uvTransform(6, uv0), uvTransform(7, uv0)));
        o.setTexcoord16(v.color0());
        float3 moved = VfxActorMovedPointSpace<VfxActorSkinnedSpace, A>.position(v);
        o.setTexcoord17(F.value(vfxVertexFacing(draw::world(), moved, VfxActorSkinnedSpace.normal(v))));
    }
};
