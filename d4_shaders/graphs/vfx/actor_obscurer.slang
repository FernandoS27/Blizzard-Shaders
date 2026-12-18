// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The view's fogged cut-outs (V5 round 3, fork H): `Obscurer`, a disc of fog that hides what lies
// behind it toward its rim, and `global_keyhole`, the fog alone where the albedo's alpha keeps.
// Both lay the effects' fog and the frame's fog volumes (forward::fogVolumes) as their colour.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// Where the obscurer's vertex program leaves its origin in view space (TEXCOORD7.xy).
public struct VfxObscurerLayout
{
    [ForceInline] public static float2 viewOrigin(Interpolants i) { return i.texcoord7().xy; }
};

/// The keyhole's albedo UV (TEXCOORD7.xy).
public struct VfxKeyholeUvs
{
    [ForceInline] public static float2 albedo(Interpolants i) { return i.texcoord7().xy; }
};

/// The depth gap the obscurer's soft edge fades in over.
static const float kObscurerSoftDistance = 0.3;

/// What the fog and the frame's fog volumes in front of view point @p viewPos lay over a
/// surface: the effects' fog (@p distance into it at @p density) dimmed by the volumes, and the
/// volumes' in-scatter. @p through returns what the volumes let through and @p hidden what the
/// fog hides. forward::foggedVolumes without the surface's colour.
float3 vfxFogInScatter(float3 viewPos, float distance, float density, float2 pixel, SamplerState volumeSampler,
                       SamplerState depthSampler, out float through, out float hidden)
{
    hidden = 1.0 - forward::fogTransmittance(distance, density);
    float3 fog = forward::fogColor(distance, viewPos) * hidden;
    float2 uv = scene::screenFromPixel(pixel);
    float4 froxel = pass134.Sample(volumeSampler, float3(uv, forward::froxelSlice(viewPos.z)));
    forward::FogVolumes v = forward::fogVolumes(uv, viewPos.z, froxel, volumeSampler, depthSampler);
    through = v.through;
    return (fog * v.through + v.froxel) + v.local;
}

/// sqrt of @p v's squares, summed in order.
float vfxObscurerLength(float3 v) { return sqrt((v.x * v.x + v.y * v.y) + v.z * v.z); }

/// `Obscurer`: Occlusion Color seen through the fog, its alpha Obscuring Strength out from its
/// origin to its rim (the view's x and y in its own units), softened where it meets the scene,
/// and, with Use Depth Masking, faded out over twice its bounds' size behind it.
public struct VfxObscurer : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3x3 viewInObject = mul(draw::objectFromWorldRotation(), (float3x3)scene::inverseView());
        float scaleY = vfxObscurerLength(float3(viewInObject[0].y, viewInObject[1].y, viewInObject[2].y));
        float scaleX = vfxObscurerLength(float3(viewInObject[0].x, viewInObject[1].x, viewInObject[2].x));
        float2 d = VfxObscurerLayout.viewOrigin(i) - i.viewPosition().xy;
        float2 scaled = float2(scaleX * d.x, scaleY * d.y);
        float rim = powExp2(sqrt(scaled.x * scaled.x + scaled.y * scaled.y), 1.0);
        float3x4 toWorld = draw::world();
        float3 extent = actor::boundsMax().xyz - actor::boundsMin().xyz;
        float size = vfxObscurerLength(float3(toWorld[0].x * extent.x, toWorld[1].y * extent.y, toWorld[2].z * extent.z));

        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float strength = (forward::softFade(gap, kObscurerSoftDistance) * (1.0 - rim)) * mat(ObscuringStrength);
        float behind = saturate(gap * (2.0 / size));
        float alpha = matOn(UseDepthMasking) ? (1.0 - behind) * strength : strength;

        float through, hidden;
        float3 fog = vfxFogInScatter(i.viewPosition(), i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy,
                                     passSampler3, passSampler0, through, hidden);
        return float4(fog + (through - through * hidden) * mat(OcclusionColor), min(max(alpha, 0.0), 1.0));
    }
};

/// `global_keyhole`: the fog's in-scatter alone, its alpha the albedo's.
public struct VfxKeyhole : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float alpha = sampleMap(albedo, VfxKeyholeUvs.albedo(i)).w;
        float through, hidden;
        float3 fog = vfxFogInScatter(i.viewPosition(), i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy,
                                     passSampler3, passSampler0, through, hidden);
        return float4(fog, alpha);
    }
};
