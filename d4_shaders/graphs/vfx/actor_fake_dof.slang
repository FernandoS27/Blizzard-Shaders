// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `environmentVFX_actor_transparent_lit_fakeDoF_noShadows_noDoF_translucent_mmos` (V5 round 3,
// fork L5): the lit fakeDoF particle's shape (graphs/vfx/particle_variants.slang) on an actor,
// recoloured as the forward uber, under the simple light without shadow maps, its falloff always
// soft and its ambient the dielectric's; then the fog volumes. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_simple_unshadowed";
__include "graphs/vfx/particle_variants";

namespace diablo4::fakedof
{
/// simplelight::shadeDielectric without shadow maps, its local lights' falloff soft.
float3 shade(float3 P, float3 N, float3 albedo, float emission)
{
    float3 front = vfx::simpleDiffuseSoft(P, N, simplelight::unshadowed());
    float3 ambient = vertexlight::shAmbient(N) * simplelight::kDielectricAmbient * scene::diffuseScale() * scene::ambientScale();
    return ((ambient + scene::diffuseScale() * front) + scene::emissionScale() * emission) * albedo;
}
} // namespace diablo4::fakedof

/// Where the fake depth of field reads what is not a UV pair: the vertex normal.
public struct VfxFakeDoFLayout
{
    [ForceInline] public static float3 normal(Interpolants i) { return i.texcoord1().xyz; }
};

/// The fake depth of field on an actor of values @p A: its shape out of focus (`14`) up close and
/// sharp past the near mask, faded up close by Near Mask Opacity, under a dissolve of fixed
/// harshness; the forward uber's recolour, alpha and Helltide's water; the values' x its glow.
public struct VfxActorFakeDoF<A : IVfxActor> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float focus = vfxParticleNearMask(i);
        float bias = scene::mipBias() - 2.0;
        float sharp = vfx::shapeMap.SampleBias(vfxShapeSampler, vfxPair(i, D4_VFX_PAIR_shape), bias).x;
        float blurred = vfx::blurredShapeMap.SampleBias(vfxShapeSampler, vfxPair(i, D4_VFX_PAIR_shapeAlt), bias).x;
        float shape = (sharp - blurred) * focus + blurred;

        float value = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x;
        float keep = saturate((VfxLayout.dissolveAmount(i) * 2.0 - 1.0) + saturate(powExp2(value, mat(AlphaDissolvePowerMax))));
        float focused = shape * focus;
        float dyeT = ((shape - focused) * mat(NearMaskOpacity) + focused) * keep;
        float2 colorUv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                             float2((dyeT - shape) * mat(ColorDissolveInfluence) + shape, 1.0 - values.z) :
                             vfxPair(i, D4_VFX_PAIR_color);
        float4 color = sampleMapWith(vfx::colorMap, vfxShapeSampler, colorUv);
        float3 painted = matOn(UseVertexColor) ? color.xyz * i.color0().xyz : color.xyz;
        float3 tinted = vfxHostileTint(vfxRecolor<A>(painted * mat(ColorGlobalTint).xyz));

        float fresnel = mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : i.texcoord(D4_VFX_FRESNEL).x;
        float shaped = (saturate(mat(AlphaBrightness) * dyeT) * color.w) * fresnel;
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);

        float glowExposed = values.x * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        float3 sea = scene::helltideWaterColor();
        float3 wetColor = matOn(RecolorForHelltideWater) ? ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * vfxWet() + tinted
                                                         : tinted;
        float3 P = i.viewPosition();
        float3 N = VfxLitFacingAlways.turn(normalize(VfxFakeDoFLayout.normal(i)), i);
        float3 lit = fakedof::shade(P, N, saturate(wetColor), emission);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
