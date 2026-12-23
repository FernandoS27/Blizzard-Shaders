// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The drifting decal (V7), `vfx_decal_flowMap_lit_normal_environment`: the lit `_flowMap`
// particle's maps (graphs/vfx/particle_variants.slang), each moved along the flow map by its own
// strength and the decal's, laid over the G-buffer.

#include "prelude.slangh"

__include "graphs/vfx/decal";
__include "graphs/vfx/particle_variants";

/// Where a decal's maps read as they drift: the particle's two phases (VfxParticleFlowedUv).
public struct VfxDecalDrift
{
    public DecalPixel pixel;
    /// The flow (`88`), -1..1.
    public float2 flow;

    public __init(DecalPixel p)
    {
        pixel = p;
        flow = toSigned(sampleMap(flowMap, p.uv(D4_VFX_PAIR_flow)).xy);
    }

    /// The map on UV set @p set, moved by @p strength.
    VfxParticleFlowedUv uv(int set, float strength)
    {
        float2 at = pixel.uv(set);
        float power = (strength * decal::strength()) * mat(ParticleFlowPower);
        float2 step = float2(power * flow.x, -(flow.y * power));
        float t = (scene::time() * kFlowMapTimeScale) * mat(ParticleFlowSpeed);
        float phase = frac(t);
        VfxParticleFlowedUv f;
        f.looped = mat(ZSwitchParticleFlowLoop) == FlowLoop.Looped;
        f.a = at - frac(t + 0.5) * step;
        f.b = at - (f.looped ? phase * step : step);
        f.weight = abs((0.5 - phase) * 2.0);
        return f;
    }
    /// Map @p map's x there, on sampler @p s.
    float read(Texture2D<float4> map, SamplerState s, int set, float strength)
    {
        VfxParticleFlowedUv f = uv(set, strength);
        return f.blend(sampleMapWith(map, s, f.a).x, sampleMapWith(map, s, f.b).x);
    }
};

/// Its noises over the shape: one, or two by Alpha Noise Multiplier alone.
public interface IVfxDecalDriftNoise
{
    /// The noise as the gradient takes it (x), and lerped toward white, as the alpha does (y).
    static float2 sample(VfxDecalDrift at);
}

public struct VfxDecalDriftNoiseOne : IVfxDecalDriftNoise
{
    public static float2 sample(VfxDecalDrift at)
    {
        float noise = at.read(vfx::noiseMap1, vfxNoiseSampler, D4_VFX_PAIR_noise1, mat(UVDistortionNoise1Strength));
        return float2(noise, towardOne(noise, mat(Noise1AlphaLerpToWhite)));
    }
};

public struct VfxDecalDriftNoiseTwo : IVfxDecalDriftNoise
{
    public static float2 sample(VfxDecalDrift at)
    {
        float2 noise1 = VfxDecalDriftNoiseOne.sample(at);
        float noise2 = at.read(vfx::noiseMap2, vfxNoiseSampler, D4_VFX_PAIR_noise2, mat(UVDistortionNoise2Strength));
        float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
        return saturate((float2(noise2, white2) * mat(AlphaNoiseMultiplier)) * noise1);
    }
};

/// The drifting decal: its colour the map's or, where Particle Color Method says so, the gradient's
/// of the same map; no swipe, no threshold.
public struct VfxDecalDrifting<N : IVfxDecalDriftNoise> : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        VfxDecalDrift at = VfxDecalDrift(p);
        float dissolve = at.read(vfx::dissolveMap, vfxNoiseSampler, D4_VFX_PAIR_dissolve, mat(UVDistortionDissolveStrength));
        float keep = decalcut::dissolved(decal::dissolveAmount(), dissolve);
        float2 noise = N.sample(at);
        VfxParticleFlowedUv shapeUv = at.uv(D4_VFX_PAIR_shape, mat(UVDistortionShapeStrength));
        float bias = scene::mipBias() - 2.0;
        float shape = shapeUv.blend(vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv.a, bias).x,
                                    vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv.b, bias).x);

        float shaped = saturate((mat(AlphaShapeNoiseMultiplier) * noise.x) * shape);
        VfxParticleFlowedUv c = at.uv(D4_VFX_PAIR_color, mat(UVDistortionColorStrength));
        float4 atA = sampleMapWith(vfx::colorMap, vfxNoiseSampler, c.a);
        float4 atB = sampleMapWith(vfx::colorMap, vfxNoiseSampler, c.b);
        float4 mapped = float4(c.blend(atA.x, atB.x), c.blend(atA.y, atB.y), c.blend(atA.z, atB.z), c.blend(atA.w, atB.w));
        float2 gradientUv = float2((keep * shaped - shaped) * mat(ColorDissolveInfluence) + shaped, 1.0 - decal::gradientV());
        float4 color = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                           sampleMapWith(vfx::colorMap, vfxShapeSampler, gradientUv) : mapped;
        float shown = saturate((shape * mat(AlphaShapeNoiseMultiplier)) * noise.y);

        DecalSurface s;
        s.albedo = vfxHostileTint(vfx::damageRemap(vfx::grade(color.xyz * decal::color())));
        s.alpha = vfxDecalExposed(saturate(((shown * keep) * color.w) * mat(AlphaBrightnessGlobal)));
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = 1.0;
        float glow = at.read(emissiveMaskMap, d4Sampler0, D4_VFX_PAIR_emissive, mat(UVDistortionEmissiveMapStrength)) *
                     decal::glow();
        s.emission = mat(RemotePlayerAlphaFadeValue) * (decal::maskedGlow(glow, s.alpha) / viewExposure());

        VfxParticleFlowedUv n = at.uv(D4_VFX_PAIR_normal, mat(UVDistortionNormal1Strength));
        float3 normalA = unpackNormal(sampleMap(vfx::normalMap, n.a).xy);
        float3 normalB = unpackNormal(sampleMap(vfx::normalMap, n.b).xy);
        float3 blended = float3(n.blend(normalA.x, normalB.x), n.blend(normalA.y, normalB.y), n.blend(normalA.z, normalB.z));
        s.normal = decal::viewNormal(i, vfx::normalIntensity(blended));
        return s;
    }
};
