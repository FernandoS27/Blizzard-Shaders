// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The translucent effect actors (V5 round 3, fork G): `environmentVFX_actor_transparent_lit_
// noShadows_translucent` and its forms, and `vfx_actor_transparent_uber_pbr_lit_noiseAdditive`.
// The forward uber's shape and colour (graphs/vfx/actor_blend.slang, or the noise-additive's
// shape), the emissive mask its glow; the colour toward Helltide's water the albedo, by Particle
// Translucency Color the light through it, under the simple light (nodes/vfx/
// simple_translucent.slang); then the fog volumes. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_blend_lit";
__include "graphs/vfx/actor_blend_simple_lit";
__include "graphs/vfx/actor_noise_additive";

/// The shape node a form takes, and the noise its alpha takes.
interface IVfxBlendShaper
{
    static VfxShape shape<D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness);
    static float alphaNoise(VfxShape v);
}

/// The forward uber's (vfxBlendShape) with noise @p N.
public struct VfxShaperBlend<N : IVfxNoise> : IVfxBlendShaper
{
    static VfxShape shape<D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness)
    {
        return vfxBlendShape<N, D>(i, values, offset, softness);
    }
    static float alphaNoise(VfxShape v) { return vfxAlphaNoise<N>(v); }
};

/// The noise-additive's (vfxBlendShapeAdditive).
public struct VfxShaperAdditive : IVfxBlendShaper
{
    static VfxShape shape<D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness)
    {
        return vfxBlendShapeAdditive<D>(i, values, offset, softness);
    }
    static float alphaNoise(VfxShape v) { return vfxAlphaNoise<VfxNoiseBrighter>(v); }
};

/// What a translucent form lights: its normal (before its back face turns it), its shadows and
/// what keeps its local lights' falloff finite.
interface IVfxTranslucentLight
{
    static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset);
    static pixellight::Shadows shadows(float3 P);
    static float epsilon();
}

/// `environmentVFX_*_noShadows`: the normal map moved by the distortion; no shadow maps, and no
/// actor's soft falloff (always soft).
public struct VfxTranslucentUnshadowed : IVfxTranslucentLight
{
    static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset) { return vfxSimpleMappedNormal<D>(i, offset); }
    static pixellight::Shadows shadows(float3 P) { return simplelight::unshadowed(); }
    static float epsilon() { return vertexlight::kSoftFalloffEpsilon; }
};

/// `_lit_noiseAdditive`: the normal map unmoved; the simple light's shadows with the per-pixel
/// light's cube bias, the actor's falloff.
public struct VfxTranslucentShadowed : IVfxTranslucentLight
{
    static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset)
    {
        return vfxSimpleMappedNormal<VfxDistortionOff>(i, offset);
    }
    static pixellight::Shadows shadows(float3 P) { return simplelight::shadowsFine(P); }
    static float epsilon()
    {
        return actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
    }
};

/// The translucent forward uber: values @p A, shape @p H, distortion @p D, light @p L and its
/// back face's normal @p F; the metal map's metal.
public struct VfxActorBlendTranslucent<A : IVfxActor, H : IVfxBlendShaper, D : IVfxDistortion, L : IVfxTranslucentLight,
                                       F : IVfxLitFacing> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = H.shape<D>(i, values, offset, vfxBlendSoftness(gap));
        float2 gradient = vfxGradientClamp(v.gradient);
        float glow = vfxEmissiveMask(i, values);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * H.alphaNoise(v)) * v.dissolve;
        float shaped = unlit * VfxFormAlphaTest.fresnelAlpha(i.texcoord(D4_VFX_FRESNEL));
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        float3 tinted = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();
        float3 wetColor = matOn(RecolorForHelltideWater) ? ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * vfxWet() + tinted
                                                         : tinted;
        float4 through = mat(ParticleTranslucencyColor);

        float3 P = i.viewPosition();
        float3 lit = simplelight::shadeTranslucent(P, F.turn(L.normal<D>(i, offset), i), saturate(wetColor),
                                                   saturate(VfxPbrMapped.metal(i)), emission,
                                                   saturate((through.w * through.xyz) * wetColor), L.shadows(P), L.epsilon());
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
