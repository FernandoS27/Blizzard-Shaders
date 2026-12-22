// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effect actors' motion blur (layer 23; V6, fork A): surfaces that smear the scene along
// their own UVs (`vfx_actor_blur`, `vfx_andariel_stormBlur`) or along two distortion maps
// (`vfx_actor_post_motionBlur_uvDist`). Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_storm";

/// Where `vfx_actor_blur`'s vertex leaves its UV sets and its fresnel.
struct ActorBlurLayout
{
    [ForceInline] static float2 noise(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] static float2 shape(Interpolants i) { return i.texcoord7().zw; }
    [ForceInline] static float4 fresnel(Interpolants i) { return i.texcoord8(); }
};

/// Where the storm's vertex leaves its UV sets (its mesh point is VfxStormLayout's).
struct StormBlurLayout
{
    [ForceInline] static float2 noise(Interpolants i) { return i.texcoord9().xy; }
    [ForceInline] static float2 shape(Interpolants i) { return i.texcoord9().zw; }
};

/// Where the UV-distorted blur's vertex leaves its UV sets.
struct DistortedBlurLayout
{
    [ForceInline] static float2 distortion1(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] static float2 distortion2(Interpolants i) { return i.texcoord8().zw; }
    [ForceInline] static float2 shape(Interpolants i) { return i.texcoord9().xy; }
};

/// `vfx_actor_blur`: the scene smeared along the surface's V (its bitangent), where the shape,
/// the noise and the vertex's fresnel show.
public struct ActorBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float noise = sampleMap(vfx::noiseMap1, ActorBlurLayout.noise(i)).x;
        float shape = sampleMap(vfx::shapeMap, ActorBlurLayout.shape(i)).x;
        float fresnel = VfxFormAlphaTest.fresnelAlpha(ActorBlurLayout.fresnel(i));
        float4 tangent = i.viewTangent();
        float3 bitangent = tangent.w * cross(i.viewNormal(), tangent.xyz);
        return float4(vfx::smearAlong(bitangent), 0.0, saturate(((noise * i.fade()) * shape) * fresnel));
    }
};

/// `vfx_andariel_stormBlur`: the scene smeared along the surface's U (its tangent), where the
/// shape and the noise show outside the storm's sphere (storm::sphere, on the actor's values).
public struct StormBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float noise = sampleMap(vfx::noiseMap1, StormBlurLayout.noise(i)).x;
        float shape = sampleMap(vfx::shapeMap, StormBlurLayout.shape(i)).x;
        float cut = saturate(storm::sphere(i, actor::vfxValues()));
        return float4(vfx::smearAlong(i.viewTangent().xyz), 0.0, (shape * noise) * cut);
    }
};

/// `vfx_actor_post_motionBlur_uvDist`: the scene smeared where two distortion maps point, each by
/// its own U and V strengths, over an alpha that fades out where the surface meets the scene.
public struct ActorDistortedBlur : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 push = vfx::mapPush1(DistortedBlurLayout.distortion1(i)) + vfx::mapPush2(DistortedBlurLayout.distortion2(i));
        float2 velocity = (push * VfxActorVertex.values(i).y) * mat(MotionBlurVelocityScale);

        float shape = sampleMap(vfx::alphaShapeMap, DistortedBlurLayout.shape(i)).x;
        return float4(velocity, 0.0, (shape * i.color0().w) * vfx::softEdge(i));
    }
};
