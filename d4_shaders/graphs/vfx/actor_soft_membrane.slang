// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unique uber's membranes (layer 22: `vfx_actor_unique_uber_lit_pbr_pbrTex_membrane` and
// its `_skinEnabled` form): the soft `_alphatest` uber (VfxActorSoftUberTested) with the shape's
// alpha also faded by the environment's soft edge, its coverage dithered by the vertex's fade,
// and Specular Reflectance in RT2.y's low bits. Under roots/blend/water_blend_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_soft";

/// `_alphatest`'s fresnel and maps, the shape's alpha by the environment's soft edge.
public struct VfxFormMembrane : IVfxTestedForm
{
    public static float fresnelAlpha(float4 fresnel) { return VfxFormAlphaTest.fresnelAlpha(fresnel); }
    public static float roughness(Interpolants i) { return VfxFormAlphaTest.roughness(i); }
    public static float metal(Interpolants i) { return VfxFormAlphaTest.metal(i); }
    public override static float shaped(Interpolants i, float shaped) { return shaped * env::softEdge(i); }
};

/// What a membrane keeps and what RT2.y's low bits hold, from its blended @p alpha.
public interface IVfxMembraneForm
{
    /// The coverage where the vertex's fade reached the dither (@p kept, 0 or 1).
    static float coverage(float kept, float alpha);
    static float reflectanceBits(float alpha);
}

/// The rigid membrane: kept by the dither alone; Specular Reflectance whole.
public struct VfxMembraneRigid : IVfxMembraneForm
{
    public static float coverage(float kept, float alpha) { return kept; }
    public static float reflectanceBits(float alpha) { return gbuffer::byteLow5(mat(SpecularReflectance)); }
};

/// `_skinEnabled`: kept by the dither and the alpha; the reflectance scaled by the alpha.
public struct VfxMembraneSkinned : IVfxMembraneForm
{
    public static float coverage(float kept, float alpha) { return kept * alpha; }
    public static float reflectanceBits(float alpha)
    {
        return round((alpha * gbuffer::kLow5Levels) * mat(SpecularReflectance)) * kByteStep;
    }
};

/// The membrane: VfxActorSoftUberTested's surface with its normal in view space, cut where the
/// vertex's fade misses the dither threshold, its metal map over F's reflectance bits.
public struct VfxActorSoftMembrane<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, F : IVfxMembraneForm> : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = VfxActorSoftUberTested<A, N, D, VfxFormMembrane, VfxNormalPlain>.evaluate(i);
        s.normal = tangentToView(s.normal, i);
        s.metal = gbuffer::byteTop3(s.metal) + F.reflectanceBits(s.alpha);
        s.coverage = F.coverage(ditherVisible(i, ditherThreshold(i.position().xy)), s.alpha);
        return s;
    }
};
