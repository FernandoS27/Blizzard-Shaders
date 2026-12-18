// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `particle_pbr` (V4): a particle drawn into the G-buffer, its colour map tinted by the
// particle and its alpha shaped by the dissolve power. Its root is
// roots/vfx/particle_gbuffer_ps.slang.

#include "prelude.slangh"

/// What `particle_pbr`'s vertex program writes.
public struct ParticlePbrLayout
{
    [ForceInline] public static float2 uv(Interpolants i) { return i.texcoord7().xy; }
    /// The particle's intensity, which scales its colour.
    [ForceInline] public static float intensity(Interpolants i) { return i.texcoord8().x; }
    [ForceInline] public static float3 viewNormal(Interpolants i) { return i.texcoord2().xyz; }
};

/// The particle's intensity is kept between 1 and this.
static const float kMaxParticleIntensity = 1000.0;

public struct ParticlePbrGBuffer : IVfxParticleGBufferGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = ParticlePbrLayout.uv(i);
        // The power runs from the material's, at COLOR1.w 0, up to 1.
        float power = (1.0 - mat(AlphaDissolvePowerMax)) * i.color1().w + mat(AlphaDissolvePowerMax);
        float4 color = albedo.SampleBias(particleAlbedoSampler, uv, scene::mipBias() - 2.0);
        Surface s;
        s.albedo = color.xyz * i.color0().xyz * clamp(ParticlePbrLayout.intensity(i), 1.0, kMaxParticleIntensity);
        s.roughness = sampleMapWith(roughness, d4Sampler0, uv).x;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = ParticlePbrLayout.viewNormal(i);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = clamp(powExp2(color.w, power), 0.0, 1.0) * i.color0().w;
        return s;
    }
};
