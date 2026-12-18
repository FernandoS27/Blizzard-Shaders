// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX uber's soft G-buffer particle (`vfx_particle_gSoft_uber_lit_dithered`, layer 22):
// the dithered G-buffer particle with its dissolve softened over the depth gap, as the forward
// particle's, and the soft edge against the scene dithered in place of its whole fade. Its
// targets' w lanes stay 0, as the G-buffer particle's (roots/vfx/particle_gbuffer_ps.slang).

#include "prelude.slangh"
__include "graphs/vfx/particle_gbuffer";

/// The uber's form with the dissolve's amount softened over the depth gap by Alpha 2 Soft
/// Distance (forward::uberDissolveAmount).
public struct VfxParticleFormSoftUber<S : IVfxParticleGBufferShape> : IVfxParticleGBufferForm
{
    public static float alpha1<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return VfxParticleFormUber<S>.alpha1<D>(i, offset);
    }
    public static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float value = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv).x;
        return vfx::uberDissolve(forward::uberDissolveAmount(VfxParticleGBufferLayout.dissolveAmount(i), gap), value);
    }
    public static float4 color<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float2 gradient)
    {
        return VfxParticleFormUber<S>.color<D>(i, offset, gradient);
    }
};

/// The colour's alpha under the dithered coverage, before its brightness.
public interface IVfxParticleSoftFresnel
{
    static float alpha(Interpolants i, float covered, float colorAlpha);
}

public struct VfxParticleSoftFresnelOff : IVfxParticleSoftFresnel
{
    public static float alpha(Interpolants i, float covered, float colorAlpha) { return covered * colorAlpha; }
};

/// Permutation flag 16: the colour's alpha by a fresnel on the vertex's normal (Fresnel Power
/// and Slope, both sides where Fresnel Double Sided).
public struct VfxParticleSoftFresnelOn : IVfxParticleSoftFresnel
{
    public static float alpha(Interpolants i, float covered, float colorAlpha)
    {
        float3 v = -i.viewPosition();
        v = rsqrt(dot(v, v)) * v;
        v = rsqrt(dot(v, v)) * v;
        float3 n = VfxParticleGBufferLayout.viewNormal(i);
        n = rsqrt(dot(n, n)) * n;
        float nDotV = dot(v, n);
        float facing = (1.0 - nDotV) - (abs(nDotV) - nDotV) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
        float fresnel = saturate(powExp2(facing, mat(FresnelPower)) * mat(FresnelSlope));
        return (fresnel * colorAlpha) * covered;
    }
};

/// VfxParticleGBufferDithered with the soft form, and the soft edge against the scene (Alpha
/// Soft Distance) against the pixel's threshold where the G-buffer form has a whole fade.
public struct VfxParticleGSoftDithered<D : IVfxParticleDistortion, N : IVfxParticleNoise, R : IVfxParticleSoftFresnel>
    : IVfxParticleGBufferGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VfxParticleGBufferFront f =
            vfxParticleGBufferFront<VfxParticleFormSoftUber<VfxParticleShapeDithered>, D, N, VfxParticleColorPlain>(i);
        float threshold = ditherThreshold(i.position().xy);
        float covered = f.keep * f.shapeAlpha >= threshold ? 1.0 : 0.0;
        float alpha = saturate(R.alpha(i, covered, f.colorAlpha) * mat(AlphaBrightnessGlobal));
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float soft = forward::softFade(gap, mat(AlphaSoftDistance));
        alpha = ((i.color0().w >= threshold ? 1.0 : 0.0) * alpha) * (soft >= threshold ? 1.0 : 0.0);

        float exposure = viewExposure();
        float glow = (f.glow * f.values.x) * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glow / exposure : glow;

        Surface s;
        s.albedo = vfxWaterAlbedo(f.base);
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = VfxParticleGBufferLayout.viewNormal(i);
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha;
        return s;
    }
};
