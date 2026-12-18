// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_playerProximityBarrier_lit` (V5 round 3, fork L4): the player proximity barrier
// (graphs/vfx/actor_barrier.slang) finished by the lit uber's tail (graphs/vfx/actor_blend_lit.slang):
// the normal map on its own set, moved by the barrier's distortion, Roughness and Metalness,
// under what the dimming lights leave (fork L1's VfxBlendLitDimmed).
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_barrier";
__include "graphs/vfx/actor_blend_lit_folded";

/// The lit barrier: the plain barrier's alpha, lit per pixel; the normal map's set moved by
/// the distortion (read again here, as the form is not handed it) by Normal 1 Strength.
public struct VfxBarrierLit : IVfxBarrierForm
{
    public static float4 finish(Interpolants i, float3 recolored, float shaped, float gap, float glow)
    {
        float fresneled = shaped * VfxFormAlphaTest.fresnelAlpha(i.texcoord(D4_VFX_FRESNEL));
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, fresneled, gap, exposure);

        float2 tiled = barrier::tiled(VfxBarrierLayout.uv0(i));
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler,
                                               matTexTransform(D4_MATTEX_BARRIER_DISTORTION, tiled)).xy);
        float2 offset = VfxActorBarrier.distortion(VfxActorBarrier.values(i), mapped);
        float2 normalUv = VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        return vfxBlendLit<VfxLitFacingNone, VfxBlendLitDimmed>(i, recolored, fresneled, glow, exposure, alpha,
                                                                unpackNormal(sampleMap(vfx::normalMap, normalUv).xy),
                                                                mat(Roughness), mat(Metalness));
    }
};
