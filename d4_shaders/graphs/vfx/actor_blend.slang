// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_blend_uber_unlit` and its forms (V3): the VFX uber of graphs/vfx/actor.slang
// drawn forward and unlit. Its dissolve and alpha soften where the surface meets the scene's
// depth, its colour is lit by its own emission alone, and the fog is laid over it.
//
// The vertex program packs the UV sets two to a TEXCOORD from 8 (D4_VFX_PAIR_<role>, as the
// G-buffer forms), and the fresnel in its last TEXCOORD (D4_VFX_FRESNEL). Its root is the
// forward particles' (roots/vfx/particle_ps.slang).

#include "prelude.slangh"

/// The forward uber: values @p A, noise @p N, distortion @p D, what the vertex fresnel scales
/// @p T, and the fog @p F.
public struct VfxActorBlendUnlit<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                                 F : IVfxBlendFog> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = vfxBlendShape<N, D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = vfxGlow(vfxEmissiveMask(i, values), T.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = unlit * T.fresnelAlpha(vertexFresnel);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return float4(F.apply(i, vfxBlendColor(recolored, shaped, glow, exposure)), alpha);
    }
};
