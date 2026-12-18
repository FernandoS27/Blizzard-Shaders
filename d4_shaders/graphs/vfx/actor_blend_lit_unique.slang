// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit forward uber's unique shaders that spell their own graph (V5 round 3, fork H):
// `vfx_actor_blend_unique_lit_pbr_dissolveByTexture`, the G-buffer VfxDissolveByTexture's
// surface (graphs/vfx/simple.slang) drawn forward, lit by the lit uber's tail
// (graphs/vfx/actor_blend_lit.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";
__include "graphs/vfx/simple";

/// `vfx_actor_blend_unique_lit_pbr_dissolveByTexture`: a flat colour, a shape cut by the
/// dissolve (softened over the scene's depth as the forward uber's), each nudged by a constant
/// (Value), the vertex fresnel's alpha and emissive over the effect's emissive mask, and a
/// constant normal; the forward alpha, lit and fogged.
public struct VfxDissolveByTextureForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        DissolveByTextureUvs uv = DissolveByTextureUvs(i);
        float3 color = mat(Color).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 dissolveUv = mat(Value) * mat(UVDistortionDissolveStrength) + uv.dissolve;
        float amount = (mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * vfxBlendSoftness(gap);
        float dissolve = vfx::uberDissolve(amount, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x);
        float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? uv.shapeSecond : uv.shape;
        shapeUv = shapeUv + mat(UVDistortionShapeStrength) * mat(Value);
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        portableClip(shape - kShapeCutoff);

        float shaped = (dissolve * shape) * (mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : uv.fresnel.x);
        float glow = vfxGlow(uv.values.x, uv.fresnel.y);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return vfxBlendLit<VfxLitFacingNone, VfxBlendLitPlain>(i, recolored, shaped, glow, exposure, alpha,
                                                               float3(kFlatNormalXy, kFlatNormalXy, 1.0), mat(Roughness),
                                                               mat(Metalness));
    }
};
