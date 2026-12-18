// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX uber's forward polar particles (V5): `vfx_particle_blend_uber_unlit_polar` and
// `_lit_polar`. Each map is read around the quad's centre as the G-buffer's polar form reads
// it (graphs/vfx/particle_gbuffer.slang); the tail and the light are the forward particle's
// (graphs/vfx/particle.slang). Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_gbuffer";

// The UV pairs are packed as the G-buffer polar form's, the normal's included though no map
// reads it; the quad's corner sits before the values (tools/d4_shaders_cfg.py).

/// The forward polar form: the G-buffer polar form's alpha 1 and colour, and its dissolve
/// with the amount faded against the scene as the forward particle's is.
public struct VfxParticleFormPolarForward : IVfxParticleGBufferForm
{
    public static float alpha1<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return VfxParticleFormPolar<true>.alpha1<D>(i, offset);
    }
    public static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        VfxParticlePolar p = VfxParticlePolar(i);
        float2 pair = vfxParticlePair(i, D4_VFX_PAIR_dissolve);
        float2 at = p.at<D>(pair, float2(mat(DissolveMaskVTiling), mat(DissolveMaskUTiling)), offset,
                            mat(UVDistortionDissolveStrength), false);
        float polar = vfxPolarRead(vfx::dissolveMap, vfxShapeSampler, at).x;
        float plain = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, D.move(pair, offset, mat(UVDistortionDissolveStrength))).x;
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        return vfx::uberDissolve(forward::uberDissolveAmount(VfxParticleLayout.dissolveAmount(i), gap),
                                 matOn(UsePolarDissolve) ? polar : plain);
    }
    public static float4 color<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float2 gradient)
    {
        return VfxParticleFormPolar<true>.color<D>(i, offset, gradient);
    }
};

/// The forward polar particle: the G-buffer particle's front on the polar form (no clip, no
/// fresnel), then the forward particle's soft edges, exposure's alpha, threshold and light.
public struct VfxParticlePolarForward<D : IVfxParticleDistortion, N : IVfxParticleNoise, S : IVfxParticleShade>
    : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxParticleGBufferFront f = vfxParticleGBufferFront<VfxParticleFormPolarForward, D, N, VfxParticleColorPlain>(i);
        float alpha = (f.shapeAlpha * f.colorAlpha) * f.keep;
        return vfxParticleForwardTail<S>(i, f.base, alpha, forward::depthGap(i.viewPosition().z, i.position().xy));
    }
};
