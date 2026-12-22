// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effect actors' distortion passes (layer 4; V6, fork A): the lit uber's and the ice armour's
// (their pass 0, ahead of their colour's), the masked single pass, and the sightless eye's. Root:
// roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// Where the uber's distortion pass leaves its UV sets and its fresnel.
struct ActorPostDistortionLayout
{
    [ForceInline] static float2 distortion1(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] static float2 shape(Interpolants i) { return i.texcoord7().zw; }
    [ForceInline] static float fresnel(Interpolants i) { return i.texcoord8().x; }
};

/// Where the masked pass leaves its UV sets.
struct ActorMaskedDistortionLayout
{
    [ForceInline] static float2 push(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] static float2 mask(Interpolants i) { return i.texcoord8().zw; }
};

/// Where the eye leaves its UV sets.
struct SightlessEyeLayout
{
    [ForceInline] static float2 distortion1(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] static float2 alpha(Interpolants i) { return i.texcoord8().zw; }
    [ForceInline] static float2 clip(Interpolants i) { return i.texcoord9().xy; }
};

/// `vfx_actor_blend_uber_lit_pbr_postDist`: a sphere map's push (Screen Distortion Global
/// Strength, wider the nearer) over a distortion map's (Screen Distortion 1 Strength, as wide at
/// any depth), under the vertex's fresnel and, kShaped, the shape. The ice armour
/// (`vfx_actor_blend_unique_sorc_ice_armor`) has no shape.
public struct ActorPostDistortion<let kShaped : bool> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 bent = vfx::pushAtDepth(vfx::sphereBend(i) * mat(ScreenDistortionGlobalStrength), i.viewPosition().z, i.fade());
        float2 uv = ActorPostDistortionLayout.distortion1(i);
        float3 drawn = mat(ScreenDistortion1Strength) * toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, uv).xyz);

        float alpha = ActorPostDistortionLayout.fresnel(i);
        if (kShaped)
            alpha = alpha * vfx::alphaShapeMap.SampleBias(vfxNoiseSampler, ActorPostDistortionLayout.shape(i),
                                                          scene::mipBias() - 2.0).x;
        return float4(drawn + bent, saturate(alpha * mat(AlphaMultiplier)));
    }
};

/// `vfx_actor_distortion_singlePass_masked`: a distortion map's push, wider the nearer, by a mask
/// and faded out where the surface meets the scene; its coverage is the material's alone.
public struct ActorMaskedDistortion : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 bend = toSigned(sampleMap(vfx::screenPushMap, ActorMaskedDistortionLayout.push(i)).xyz);
        float mask = sampleMap(vfx::shapeMap, ActorMaskedDistortionLayout.mask(i)).x;
        float strength = vfx::distortionStrength(VfxActorVertex.values(i));
        float3 push = ((bend * mat(UVDistortionGlobalStrength)) * strength) * mask;

        return float4(vfx::pushAtDepth(push, i.viewPosition().z, i.fade()) * vfx::softEdge(i), mat(AlphaBrightnessGlobal));
    }
};

/// `IGC_vfx_Actor_SightlessEye_post_distortion`: the skinned uber's UV distortion as the push, at
/// the cinematic's own strength, under an alpha map cut where the clip map's alpha is under half.
public struct SightlessEyeDistortion : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 bend = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, SightlessEyeLayout.distortion1(i)).xy);
        float2 push = VfxActorSkinned.distortion(actor::vfxValues(), bend) * mat(IGCPostDistortionGlobalStrength);
        float kept = sampleMap(vfx::eyeClipMap, SightlessEyeLayout.clip(i)).w < 0.5 ? 0.0 : 1.0;
        return float4(push, 0.0, sampleMap(vfx::eyeAlphaMap, SightlessEyeLayout.alpha(i)).x * kept);
    }
};
