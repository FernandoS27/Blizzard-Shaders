// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_blend_unique_sorc_ice_armor`'s colour, laid over the scene its pass 0 bent
// (graphs/screen/actor_distortion.slang): the lit uber (graphs/vfx/actor_blend_lit.slang) on a
// dielectric that takes no turned normal, glowing by a second emissive mask, under shadows read
// with one tap (simplelight::shadowsFine). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_blend_lit";
__include "graphs/vfx/legacy_lit";
__include "graphs/vfx/sphere_lit";

#ifndef D4_VFX_PAIR_mask2
#define D4_VFX_PAIR_mask2 0
#endif

/// The ice's glow: both emissive masks, the first by the actor's value, by the vertex's
/// @p fresnel plus Fresnel Add Emissive; with no fresnel whole, unless the blend adds.
float vfxIceGlow(Interpolants i, float3 values, float fresnel)
{
    float plain = mat(FresnelEmissiveBlendMode) == FresnelBlend.Add ? 0.0 : 1.0;
    float masks = sampleMap(vfx::iceGlowMask, vfxPair(i, D4_VFX_PAIR_mask2)).x + vfxEmissiveMask(i, values);
    return masks * (mat(ZSwitchActorFresnelEmissiveMethod) == FresnelMethod.None ? plain : mat(FresnelAddEmissive) + fresnel);
}

/// The ice armor: noise @p N, distortion @p D (which leaves the normal and the masks where they
/// are).
public struct VfxIceArmor<N : IVfxNoise, D : IVfxDistortion> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float3 values = VfxActorVertex.values(i);
        float2 offset = D.offset<VfxActorVertex>(i, values);
        float gap = forward::depthGap(P.z, i.position().xy);
        VfxShape v = vfxBlendShape<N, D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float shaped = (saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve) *
                       VfxFormAlphaTest.fresnelAlpha(vertexFresnel);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? vfxGradientClamp(v.gradient) : colorUv).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);
        float3 albedo = saturate(vfxWetTinted(recolored, shaped));

        float exposure = viewExposure();
        float glow = vfxExposedGlow(vfxIceGlow(i, values, VfxFormAlphaTest.fresnelEmissive(vertexFresnel)), exposure);
        float3 n = vfxNormalIntensity(unpackNormal(sampleMap(vfx::normalMap, vfxPair(i, D4_VFX_PAIR_normal)).xy));
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), normalize(-P), albedo, 0.0,
                                                 vfxWetRoughness(mat(Roughness), shaped));
        float3 lit = dielectriclight::shadeUnder(px, simplelight::shadowsFine(px.P), albedo, albedo * glow, vfxNoiseSampler,
                                                 vfxLitFalloffEpsilon());
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      vfxBlendAlpha(i, shaped, gap, exposure));
    }
};
