// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The particles that bend the scene (V6, layer 4): `vfx_particle_post_distortion`, its `_polar`
// and `_fullScreen` forms, and the cinematics' (`IGC_vfx_particle_post_distortion`, the
// Sightless Eye's). Their root is roots/vfx/screen_vector_ps.slang; graphs/screen/
// particle_motion_blur.slang smears the scene by the same pieces.

#include "prelude.slangh"

__include "graphs/vfx/death_screen";
__include "graphs/vfx/particle_gbuffer";

// The UV pairs are packed two to a TEXCOORD from 7 (D4_VFX_PAIR_<name>), a polar form's corner
// and the values after them (D4_VFX_FRESNEL - 1), as the forward particle's.

/// Where a screen particle's vector comes from, before the particle's own strength.
public interface IVfxScreenWarp
{
    static float2 offset(Interpolants i);
    /// What the material scales the vector by last.
    static float scale() { return 1.0; }
}

/// The two distortion maps (`105`, `106`), each on its UV pair.
public struct VfxScreenWarpTwoMaps : IVfxScreenWarp
{
    public static float2 offset(Interpolants i)
    {
        return vfx::mapPush1(vfxParticlePair(i, D4_VFX_PAIR_distortion)) + vfx::mapPush2(vfxParticlePair(i, D4_VFX_PAIR_distortion2));
    }
};

/// The cinematics': both maps pushed along a flow map (`88`) masked by its mask (`107`), by UV
/// Distortion Global Strength. The push grows with the time at Flow Speed and starts over, eased
/// into the same half a period on so the restart does not show.
public struct VfxScreenWarpFlowed : IVfxScreenWarp
{
    public static float2 offset(Interpolants i)
    {
        float2 flow = toSigned(sampleMap(flowMap, vfxParticlePair(i, D4_VFX_PAIR_flow)).xy);
        float mask = sampleMap(vfx::flowMaskMap, vfxParticlePair(i, D4_VFX_PAIR_mask)).x;
        float clock = scene::time() * mat(FlowSpeed);
        float phase = frac(clock);
        float eased = abs(toSigned(phase)) * (frac(clock + 0.5) - phase) + phase;
        float2 push = ((flow * mask) * mat(UVDistortionGlobalStrength)) * eased;
        float2 along = float2(-push.x, push.y);
        return vfx::mapPush1(vfxParticlePair(i, D4_VFX_PAIR_distortion) + along) +
               vfx::mapPush2(vfxParticlePair(i, D4_VFX_PAIR_distortion2) + along);
    }
    public override static float scale() { return mat(IGCPostDistortionGlobalStrength); }
};

/// How much of its vector a screen particle lays over the target.
public interface IVfxScreenCoverage
{
    /// The shape by the vertex's alpha, before the soft edge.
    static float shape(Interpolants i);
    /// What masks it after the edge.
    static float mask(Interpolants i) { return 1.0; }
}

/// The shape (`12`) alone.
public struct VfxScreenCoverageShape : IVfxScreenCoverage
{
    public static float shape(Interpolants i)
    {
        return sampleMapWith(vfx::shapeMap, vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape)).x * i.color0().w;
    }
};

/// The shape by Alpha Shape-Noise Multiplier, under noise 2 (`98`) by Alpha Noise Multiplier and
/// noise 1 (`97`), each through its Inverse.
public struct VfxScreenCoverageNoise : IVfxScreenCoverage
{
    public static float shape(Interpolants i)
    {
        float2 noise = VfxParticleNoiseTwo.sample<VfxParticleDistortionOff>(i, float2(0.0, 0.0));
        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape)).x;
        return ((mat(AlphaShapeNoiseMultiplier) * i.color0().w) * shape) *
               saturate((noise.y * mat(AlphaNoiseMultiplier)) * noise.x);
    }
};

/// `_polar`: C's coverage, masked by noise 1 (`97`) read around the quad's centre.
public struct VfxScreenCoveragePolar<C : IVfxScreenCoverage> : IVfxScreenCoverage
{
    public static float shape(Interpolants i) { return C.shape(i); }
    public override static float mask(Interpolants i)
    {
        return vfxParticlePolarNoise<VfxParticleDistortionOff>(i, float2(0.0, 0.0), vfx::noiseMap1, vfxNoiseSampler,
                                                               D4_VFX_PAIR_noise1, float2(mat(Noise1VTiling), mat(Noise1UTiling)),
                                                               0.0);
    }
};

/// Whether a screen particle fades out where it meets the scene.
public interface IVfxScreenEdge
{
    static float edge(Interpolants i);
}

/// Over Alpha Soft Distance.
public struct VfxScreenEdgeSoft : IVfxScreenEdge
{
    public static float edge(Interpolants i) { return vfx::softEdge(i); }
};

/// `_fullScreen`: no edge, since it is drawn over everything.
public struct VfxScreenEdgeNone : IVfxScreenEdge
{
    public static float edge(Interpolants i) { return 1.0; }
};

/// A particle that moves the scene by W's vector, by the vertex's light (1, as these are unlit)
/// and the particle's distortion strength, where C covers it.
public struct VfxScreenParticle<W : IVfxScreenWarp, C : IVfxScreenCoverage, E : IVfxScreenEdge> : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 offset = W.offset(i);
        float coverage = (C.shape(i) * E.edge(i)) * C.mask(i);
        float2 strength = VfxParticleLayout.vertexLight(i).xy * VfxParticleLayout.values(i).y;
        return float4((strength * offset) * W.scale(), 0.0, coverage);
    }
};

/// The Sightless Eye's: the first distortion map alone, by IGC Post Distortion Global Strength.
/// Its coverage is the low-health screen's alpha (graphs/vfx/particle_unique.slang): the shape
/// (cut where empty) under two noises scrolled around the centre, dissolved, by Alpha Brightness
/// Global; the map's offset moves each of them too.
public struct VfxScreenParticleSightlessEye : IScreenVectorGraph
{
    /// The noises, each at its polar UV with its own gradients: noise 1 (x) about its pair's
    /// centre, noise 2 (y) with its radius by Death Screen Layer 2 Scale.
    static float2 noises(Interpolants i, float2 offset)
    {
        float2 c = toSigned(vfxParticlePair(i, D4_VFX_PAIR_noise1));
        float2 polar1 = float2(sqrt(c.x * c.x + c.y * c.y), angleTurns(c.y, c.x));
        float2 uv1 = vfxDeathScreenScrolled(polar1, float2(mat(PolarUVsNoiseUScrollSpeed), mat(PolarUVSNoiseVScrollSpeed)),
                                            float2(mat(Layer1UScale), mat(Layer1VScale)));
        float2 polar2 = vfxDeathScreenLayer(vfxParticlePair(i, D4_VFX_PAIR_noise2), mat(DeathScreenLayer2Scale));
        float2 uv2 = vfxDeathScreenScrolled(polar2, float2(mat(PolarUVSNoise2UScrollSpeed), mat(PolarUVSNoise2VScrollSpeed)),
                                            float2(mat(Layer2UScale), mat(Layer2VScale)));
        uv1 = VfxParticleDistortionMapped.move(uv1, offset, mat(UVDistortionNoise1Strength));
        uv2 = VfxParticleDistortionMapped.move(uv2, offset, mat(UVDistortionNoise2Strength));
        return float2(sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, uv1).x, sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, uv2).x);
    }

    public static float4 evaluate(Interpolants i)
    {
        float2 offset = VfxParticleDistortionMapped.offset(i);
        float2 noise = noises(i, offset);
        float2 shapeUv = VfxParticleDistortionMapped.move(vfxParticlePair(i, D4_VFX_PAIR_shape), offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        float alpha1 = matOn(Alpha1Inverse) ? 1.0 - shape : shape;
        portableClip(alpha1 - kShapeCutoff);

        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float keep = VfxParticleDissolveOn.keep<VfxParticleDistortionMapped>(i, offset, gap);
        float white = towardOne(noise.x, mat(Noise1AlphaLerpToWhite)) * towardOne(noise.y, mat(Noise2AlphaLerpToWhite));
        float shaped = saturate((alpha1 * saturate(white * mat(AlphaNoiseMultiplier))) * mat(AlphaShapeNoiseMultiplier));
        float alpha = shaped * keep;
        float coverage = saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w;
        return float4((offset * VfxParticleLayout.vertexLight(i).xy) * mat(IGCPostDistortionGlobalStrength), 0.0, coverage);
    }
};
