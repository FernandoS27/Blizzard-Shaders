// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The old actors that bend the scene as a glass ball does (V6, fork L):
// `actor_distortionSphere_uber` and `werewolf_stealth_cleankThisShaderUp` (one graph),
// `distortionSphere_lit`, `particle_actor_shockWave` and `particle_actor_shockWave_am2x_doubleSided`.
// Their vector is a sphere map's, read where the normal points across the view; it shrinks with
// distance, and a fresnel of the view is its coverage.
// Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// What the spheres' vertex programs pass: the distortion's UV and the shape's in one
/// TEXCOORD, the uber's in 8, the double-sided shock wave's in 7.
public struct VfxLegacySphereUvs
{
    [ForceInline] public static float4 uber(Interpolants i) { return i.texcoord8(); }
    [ForceInline] public static float4 shockWave(Interpolants i) { return i.texcoord7(); }
};

/// `distortionSphere_lit`: the sphere's vector by its two strengths and the fade; the rim, or its
/// complement by Fresnel Inverse.
public struct VfxLegacySphereLit : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 bent = (vfx::sphereBend(i) * mat(UVDistortionGlobalStrength)) * mat(DistortionMultiplier);
        return float4(vfx::pushAtDepth(bent, i.viewPosition().z, i.fade()),
                      saturate(invertBy(vfx::distortionRim(i), mat(FresnelInverse))));
    }
};

/// `particle_actor_shockWave`: the sphere's vector by its strength and the fade, over the rim.
public struct VfxLegacyShockWave : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 bent = vfx::sphereBend(i) * mat(UVDistortionGlobalStrength);
        return float4(vfx::pushAtDepth(bent, i.viewPosition().z, i.fade()), saturate(vfx::distortionRim(i)));
    }
};

/// `particle_actor_shockWave_am2x_doubleSided`: the shock wave plus a distortion map on the
/// mesh's UV, which neither distance nor the fade weakens; the rim by the shape.
public struct VfxLegacyShockWaveMasked : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 uv = VfxLegacySphereUvs.shockWave(i);
        float4 wave = VfxLegacyShockWave.evaluate(i);
        float3 push = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, uv.xy).xyz);
        float shape = vfx::alphaShapeMap.SampleBias(vfxNoiseSampler, uv.zw, scene::mipBias() - 2.0).x;
        return float4(mat(UVDistortion1UVMultiplier) * push + wave.xyz, (wave.w * shape) * mat(AlphaMultiplier));
    }
};

/// `actor_distortionSphere_uber`: the sphere's vector plus a distortion map's push, by the
/// effect's own strength; the coverage a fresnel (of the front alone unless Fresnel Double
/// Sided) by the shape and Alpha Brightness, softened against the scene.
public struct VfxLegacySphereUber : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 uv = VfxLegacySphereUvs.uber(i);
        // The game makes the view's direction unit twice, which rounds.
        float facing = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float folded = (abs(facing) - facing) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
        float rim = powExp2((1.0 - facing) - folded, mat(PostDistortionFresnelPower));
        float fresnel = invertBy(saturate(rim * mat(PostDistortionFresnelSlope)), asSwitch(mat(PostDistFresnelInverse)));

        float2 push = (vfx::mapPush1(uv.xy) * mat(UVDistortionGlobalStrength)) * actor::vfxValues().y;
        float2 bent = (mat(PostDistortionGlobalStrength) * (vfx::sphereBend(i).xy + push)) * mat(PostDistortionOverdrive);

        float shape = sampleMap(vfx::distortionSphereMask, uv.zw).x;
        float coverage = saturate(((mat(AlphaShapeNoiseMultiplier) * fresnel) * shape) * mat(AlphaBrightness));
        return float4(bent / -i.viewPosition().z, 0.0, legacy::softened(coverage, vfx::gapBehind(i)) * i.fade());
    }
};
