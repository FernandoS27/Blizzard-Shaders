// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The god rays and the resurrection's ray (V5 round 3, fork U): `vfx_actor_env_godray`,
// `vfx_actor_ToD_godray` and `vfx_actor_unique_resurrect_godRay_actor_cameraFade`. Each is the
// unlit uber's forward surface (graphs/vfx/actor_blend.slang) on a rigid actor's values: the
// god rays fade in past a near distance and glow by the material's Emissive, the time of day's
// ray takes its tint and its noise's white from the day, and the resurrection's ray fades
// toward the camera. The UV pairs are packed from TEXCOORD8 (D4_VFX_PAIR_<role>), the vertex
// fresnel after them (D4_VFX_FRESNEL). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

namespace diablo4::godray
{
/// The resurrection's ray fades in over 15 units from the eye, by the fourth power.
static const float kInvCameraFadeDistance = asfloat(0x3D888889u);
static const float kCameraFadePower = 4.0;

/// The god ray's fade in from the camera: 0..1 across Near Mask Min..Max of the view depth,
/// smoothed, raised to Near Mask Power.
public float nearMask(Interpolants i)
{
    float t = saturate((-i.viewPosition().z - mat(NearMaskMinGodray)) / (mat(NearMaskMaxGodray) - mat(NearMaskMinGodray)));
    return powExp2(saturate(smoothCurve(t)), mat(NearMaskPowerGodray));
}

/// The resurrection's fade toward the camera: the pixel's distance from the eye over 15, to the
/// fourth, at most 1.
public float cameraFade(Interpolants i)
{
    float3 v = i.viewPosition();
    float3 eye = scene::vfxEyePosition();
    float3 d;
    [ForceUnroll]
    for (uint axis = 0; axis < 3; axis++)
    {
        float4 row = scene::inverseViewRow(axis);
        d[axis] = (row.w - eye[axis]) + mad(row.z, v.z, mad(row.y, v.y, row.x * v.x));
    }
    float distance = sqrt((d.x * d.x + d.y * d.y) + d.z * d.z);
    return saturate(abs(powExp2(distance * kInvCameraFadeDistance, kCameraFadePower)));
}
} // namespace diablo4::godray

/// What a god ray takes its own way: its colour's recolour, its alpha noise and its glow.
public interface IVfxGodrayForm
{
    static float3 recolor(float3 color);
    /// The alpha noise from noise 1 and 2, @p noise1 and @p noise2.
    static float alphaNoise<N : IVfxNoise>(float noise1, float noise2);
    /// The glow from the rigid actor's emissive scale @p values.x and the vertex fresnel.
    static float glow(float3 values, float4 vertexFresnel);
}

/// `vfx_actor_env_godray`: the uber's recolour by Color Global Tint; Emissive by the actor's
/// scale, by the fresnel where the emissive method takes it (else by the blend's identity).
public struct VfxGodrayEnv : IVfxGodrayForm
{
    public static float3 recolor(float3 color) { return vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz); }
    public static float alphaNoise<N : IVfxNoise>(float noise1, float noise2)
    {
        return N.alpha(towardOne(noise1, mat(Noise1AlphaLerpToWhite)), towardOne(noise2, mat(Noise2AlphaLerpToWhite)));
    }
    public static float glow(float3 values, float4 vertexFresnel)
    {
        float identity = mat(FresnelEmissiveBlendMode) == FresnelBlend.Add ? 0.0 : 1.0;
        float fresnel = mat(ZSwitchActorFresnelEmissiveMethod) == FresnelMethod.None ? identity
                      : mat(FresnelAddEmissive) + VfxFormAlphaTest.fresnelEmissive(vertexFresnel);
        return (mat(Emissive) * values.x) * fresnel;
    }
};

/// `vfx_actor_ToD_godray`: tinted from night to day by the daylight, graded and remapped (no hue
/// shift); noise 1's white lerped from Noise 2's lerp (night) to Noise 1's (day), noise 2's by
/// Noise 3's; Emissive by the actor's scale through the uber's fresnel glow.
public struct VfxGodrayTimeOfDay : IVfxGodrayForm
{
    public static float3 recolor(float3 color)
    {
        float3 tint = lerp(mat(IGCToDNightColorGlobalTint).xyz, mat(IGCToDDayColorGlobalTint).xyz, scene::daylight());
        return vfx::damageRemap(vfx::grade(color * tint));
    }
    public static float alphaNoise<N : IVfxNoise>(float noise1, float noise2)
    {
        float white2 = towardOne(noise2, mat(Noise3AlphaLerpToWhite));
        float white1 = towardOne(noise1, lerp(mat(Noise2AlphaLerpToWhite), mat(Noise1AlphaLerpToWhite), scene::daylight()));
        return N.alpha(white1, white2);
    }
    public static float glow(float3 values, float4 vertexFresnel)
    {
        return vfxGlow(mat(Emissive) * values.x, VfxFormAlphaTest.fresnelEmissive(vertexFresnel));
    }
};

/// A god ray: the unlit uber on the rigid actor's values with noise @p N and distortion @p D,
/// in form @p G; its alpha by Alpha Brightness and the near mask.
public struct VfxActorGodray<N : IVfxNoise, D : IVfxDistortion, G : IVfxGodrayForm> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorVertex.values(i);
        float2 offset = D.offset<VfxActorVertex>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = vfxBlendShape<N, D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 gradient = vfxGradientClamp(v.gradient);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = G.recolor(color);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * G.alphaNoise<N>(v.noise1, v.noise2)) * v.dissolve;
        float shaped = ((unlit * VfxFormAlphaTest.fresnelAlpha(vertexFresnel)) * mat(AlphaBrightness)) * godray::nearMask(i);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        float glow = G.glow(values, vertexFresnel);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, shaped, glow, exposure)), alpha);
    }
};

/// The resurrection's ray: the unlit uber on the rigid actor's values with noise @p N and
/// distortion @p D, the emissive mask its glow without a fresnel, its alpha faded toward the
/// camera after the threshold.
public struct VfxActorCameraFaded<N : IVfxNoise, D : IVfxDistortion> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorVertex.values(i);
        float2 offset = D.offset<VfxActorVertex>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = vfxBlendShape<N, D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 gradient = vfxGradientClamp(v.gradient);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = unlit * VfxFormAlphaTest.fresnelAlpha(vertexFresnel);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure) * godray::cameraFade(i);
        float glow = vfxEmissiveMask(i, values);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, shaped, glow, exposure)), alpha);
    }
};
