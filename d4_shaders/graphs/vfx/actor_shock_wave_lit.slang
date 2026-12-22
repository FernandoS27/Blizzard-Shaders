// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `particle_actor_shockWave_am2x_doubleSided`'s colour, laid over the scene its pass 0 bent
// (graphs/screen/legacy_sphere.slang): the shock wave's mirror ball
// (graphs/vfx/actor_unlit_pass.slang) as the albedo of a smooth dielectric
// (nodes/vfx/pixel_lighting_smooth.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_folded";
__include "graphs/vfx/sphere_lit";

/// The masked shock wave's interpolants: the normal map's UV and the shape's in one TEXCOORD.
public struct VfxShockWaveUvs
{
    [ForceInline] public static float2 normal(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 shape(Interpolants i) { return i.texcoord7().zw; }
};

/// The wave fades out over this much of the depth to the scene, by its reciprocal.
static const float kShockWaveSoftScale = 10.0;

/// The mirror ball where the view reflects off the mesh's own normal, by Color Intensity, lit on
/// the mapped one; its alpha the rim of Fresnel Color Power (what faces the camera by Fresnel
/// Inverse) by the shape, softened against the scene. No glow, no fog.
public struct VfxShockWaveLit : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float3 toEye = normalize(-P);
        float3 N = i.viewNormal();
        float facing = saturate(powExp2(abs(dot(toEye, N)), mat(FresnelColorPower)));
        float rim = lerp(1.0 - facing, facing, mat(FresnelInverse));
        float shape = vfx::alphaShapeMap.SampleBias(vfxNoiseSampler, VfxShockWaveUvs.shape(i), scene::mipBias() - 2.0).x;
        // The game normalizes the unit view direction once more.
        float2 ball = vfxMirrorBall(reflect(normalize(-toEye), normalize(N)));
        float3 n = unpackNormal(sampleMap(normal, VfxShockWaveUvs.normal(i)).xy);
        float soft = saturate(forward::depthGap(P.z, i.position().xy) * kShockWaveSoftScale);
        float3 color = sampleMap(vfx::mirrorBallMap, float2(ball.x + 0.5, 0.5 - ball.y)).xyz;
        float alpha = (((rim * i.fade()) * shape) * mat(ColorPassAlphaMultiplier)) * soft;
        float3 albedo = saturate(mat(ColorIntensity) * color);
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), toEye, albedo, 0.0, 0.0);
        return float4(smoothlight::shadeDimmed(px, albedo, 0.0, vfxNoiseSampler, vfxLitFalloffEpsilon()), alpha);
    }
};
