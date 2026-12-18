// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The tail the forward programs share (V3): the soft edges against the scene's depth, the
// effects' fog and the frame's fog volumes, and the exposure's alpha. A forward graph returns
// one colour and alpha, which the pass's blend lays over the scene (roots/vfx/particle_ps.slang).
// The uber's recolour and dissolve, which its G-buffer forms share, are nodes/vfx/uber.slang's.

#include "prelude.slangh"

namespace diablo4::forward
{
/// The scene's view-space z under pixel @p pixel: the scene's depth (pass texture 39, through
/// the pass's sampler 4) unprojected.
public float sceneViewZ(float2 pixel)
{
    float2 uv = scene::screenFromPixel(pixel);
    return scene::viewZFromDepth(pass39.SampleLevel(passSampler4, uv, 0.0).x);
}

/// How far the scene lies behind a surface at view-space z @p viewZ, at pixel @p pixel.
public float depthGap(float viewZ, float2 pixel) { return viewZ - sceneViewZ(pixel); }

/// A soft edge over the depth gap: 0 where the effect meets the scene, 1 from @p distance on.
public float softFade(float gap, float distance) { return saturate(gap * (1.0 / distance)); }

/// The fog's colour along the ray to view-space point @p viewPos, @p distance into the fog
/// (FOG0): the near colour toward the far by a smoothstep over the fog's range, then toward
/// the sun's colour as the ray looks into the sun, as much as the sun stands up.
public float3 fogColor(float distance, float3 viewPos)
{
    float t = saturate(distance / (scene::fogRange() + kFloatEpsilon));
    float3 color = (scene::fogFarColor() - scene::fogNearColor()) * smoothCurve(t) + scene::fogNearColor();
    float invLen = rsqrt(dot(viewPos, viewPos));
    float3 sun = scene::fogSunDirection();
    float up = saturate(dot(float3(0.0, 0.0, 1.0), sun));
    float glow = 1.0;
    if (abs(scene::fogSunPower()) > kFloatEpsilon)
        glow = powExp2(saturate(dot(-(viewPos * invLen), sun)), scene::fogSunPower());
    return (scene::fogSunColor() - color) * (glow * up) + color;
}

/// How much of a colour the fog lets through, @p distance into it at the vertex's @p density.
public float fogTransmittance(float distance, float density)
{
    return exp2(((density * kNegLog2E) * distance) * scene::vfxFogDensity());
}

/// @p color seen through the fog.
public float3 fogged(float3 color, float distance, float density, float3 viewPos)
{
    float transmittance = fogTransmittance(distance, density);
    return fogColor(distance, viewPos) * (1.0 - transmittance) + color * transmittance;
}

/// @p color seen through the fog and a volume the vertex lit (in-scatter xyz, transmittance w):
/// the fog takes the volume's share of what it hides.
public float3 foggedVolume(float3 color, float distance, float density, float3 viewPos, float4 volume)
{
    float hidden = (1.0 - fogTransmittance(distance, density)) * volume.w;
    return (hidden * fogColor(distance, viewPos) + volume.xyz) + (volume.w - hidden) * color;
}

/// The frame's fog volumes in front of a point: the froxel volume's in-scatter, a local fog
/// volume's, and what both let through.
public struct FogVolumes
{
    public float3 froxel;
    public float3 local;
    public float through;
};

/// The froxel volume's (frame texture 134's) slice at view depth @p viewZ.
public float froxelSlice(float viewZ) { return log2(-viewZ) / scene::froxelFog().x; }

/// The fog volumes at screen point @p uv in front of view depth @p viewZ, @p froxel the froxel
/// volume read at its slice: the local volume (scene::localFogVolume) over its thickness from
/// its near face (227, view z) to its far one (226, a depth read through @p depthSampler), its
/// colour (xyz) and density (w) in 225 [inferred].
public FogVolumes fogVolumes(float2 uv, float viewZ, float4 froxel, SamplerState volumeSampler, SamplerState depthSampler)
{
    float near = pass227.SampleLevel(volumeSampler, uv, 0.0).x;
    float4 medium = pass225.SampleLevel(volumeSampler, uv, 0.0);
    float farZ = scene::viewZFromDepth(pass226.SampleLevel(depthSampler, uv, 0.0).x);
    float4 volume = scene::localFogVolume();
    float thickness = max(((near - viewZ) + volume.x) + farZ, 0.0);
    float density = (medium.w * volume.y) * thickness;
    float depth = ((volume.w * (volume.z + volume.y)) * medium.w) * thickness;
    float strength = scene::froxelFog().y;
    float transmit = (froxel.w - 1.0) * strength + 1.0;
    FogVolumes v;
    v.froxel = froxel.xyz * strength;
    v.local = ((medium.xyz * volume.w) * density) * transmit;
    v.through = saturate(exp2((depth - log2(transmit) * kLn2) * kNegLog2E));
    return v;
}

/// @p color at view point @p viewPos seen through the effects' fog (@p distance into it at
/// @p density), then the fog volumes in front of pixel @p pixel, which dim both by what they
/// hide; the volumes read through @p volumeSampler, the far face's depth through @p depthSampler.
public float3 foggedVolumes(float3 color, float3 viewPos, float distance, float density, float2 pixel,
                            SamplerState volumeSampler, SamplerState depthSampler)
{
    float hidden = 1.0 - fogTransmittance(distance, density);
    float3 fog = fogColor(distance, viewPos) * hidden;
    float2 uv = scene::screenFromPixel(pixel);
    float4 froxel = pass134.Sample(volumeSampler, float3(uv, froxelSlice(viewPos.z)));
    FogVolumes v = fogVolumes(uv, viewPos.z, froxel, volumeSampler, depthSampler);
    return ((fog * v.through + v.froxel) + v.local) + (v.through - v.through * hidden) * color;
}

/// The alpha the view's exposure keeps: Low EV Alpha at an eighth or under, High EV Alpha at
/// two or over (exposureLevel).
public float exposureAlpha(float exposure)
{
    return (mat(HighEVAlpha) - mat(LowEVAlpha)) * exposureLevel(exposure) + mat(LowEVAlpha);
}

/// The alpha under its threshold, 0.
public float thresholded(float alpha) { return (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha; }

/// The dissolve's amount the vertex carries, faded where Use Alpha 2 Soft Distance is on
/// over Alpha 2 Soft Distance of depth gap @p gap.
public float uberDissolveAmount(float amount, float gap)
{
    return matOn(UseAlpha2SoftDistance) ? softFade(gap, mat(Alpha2SoftDistance)) * amount : amount;
}
} // namespace diablo4::forward

/// Where the forward actors' and trails' vertex programs leave the vertex's fog density
/// (TEXCOORD5); the particles' is VfxParticleLayout's.
public struct VfxForwardLayout
{
    [ForceInline] public static float fogDensity(Interpolants i) { return i.texcoord5().x; }
};
