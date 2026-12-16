// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex halves of P31's actor effects (fork B) that VfxActorListUvs
// (vfx_uvs.slang) cannot route.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `vfx_houdiniVAT_gBuffer_gradient_lit`: VfxSimulationUvs's fresnel terms at TEXCOORD9,
/// uv0 raw at TEXCOORD7.
public struct VfxHoudiniVatUvs : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        o.setTexcoord7(float4(v.texcoord0().xy, 0.0, 0.0));
        float3 p, n;
        VfxSimulationPose.pose(v, p, n);
        float l = log2(vfxVertexFacing(draw::world(), p, v.normal().xyz));
        o.setTexcoord9(float4(vfxFresnelTerm(l, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor)),
                              vfxFresnelTerm(l, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive),
                                             mat(FresnelInverseEmissive)),
                              0.0, 0.0));
    }
};

/// An actor form whose sets L routes (an EnvUvList), with F's fresnel at TEXCOORDkFresnel.
public struct VfxActorRoutedUvs<S : IVfxActorSpace, F : IVfxVertexFresnel, L : vertex::IGraph, let kFresnel : int>
    : vertex::IGraph
{
    public static void vertex(VertexIn v, inout Interpolants o)
    {
        vfxSetColor(v, o);
        S.raw(v, o);
        L.vertex(v, o);
        o.setTexcoord(kFresnel, F.value(vfxVertexFacing(S.world(v), S.position(v), S.normal(v))));
    }
};
