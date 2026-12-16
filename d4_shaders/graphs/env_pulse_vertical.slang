// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_emissive_pulseVertically`: the props' pulsing glow whose
// wave is a band sweeping along the object's bounds (TEXCOORD7, the object
// position) instead of a cosine.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The band, Env Pulse Mask Width wide, sweeping the bounds' axis
/// (Gradient Masking Direction) at Speed, sharpened by Env Pulse Mask Power.
float verticalPulse(float4 objectPos)
{
    float width = mat(EnvPulseMaskWidth);
    float front = frac(scene::time() * mat(Speed)) * (width * 2.0 + 1.0) - width;
    float axis = mat(GradientMaskingDirection);
    float h = axis == 0.0 ? actor::boundsAt(objectPos, 0)
            : axis == 1.0 ? actor::boundsAt(objectPos, 1)
            : actor::boundsAt(objectPos, 2);
    float lead = saturate((h - front) / width);
    float trail = saturate(((width - front) + h) / width);
    float band = smoothCurve(trail) - smoothCurve(lead);
    return pow(band, mat(EnvPulseMaskPower));
}
} // namespace diablo4::env

public struct EnvPropPulseVertical : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float4 base = sampleMap(albedo, uv);
        float wave = env::verticalPulse(i.texcoord7());
        float glow = env::sharpenedMask(sampleMap(tex86, uv).x) *
                     (mat(EmissiveMin) + wave * env::pulseNoise(i.texcoord8().xy)) * mat(EmissiveMultiplier);
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::pulseSurface(i, uv, threshold);
        s.albedo = env::pulseColor(base.rgb, wave, saturate(glow));
        s.emission = env::pulseEmission(glow, threshold);
        s.alpha = base.a;
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `scene_def_gbuff_emissive_pulseVertically`: the same band without the hit
/// flash, the glow's factors in the scene's order.
public struct EnvScenePulseVertical : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float4 base = sampleMap(albedo, uv);
        float wave = env::verticalPulse(i.texcoord7());
        float glow = mat(EmissiveMultiplier) * (mat(EmissiveMin) + wave * env::pulseNoise(i.texcoord8().xy)) *
                     env::sharpenedMask(sampleMap(tex86, uv).x);
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::pulseSurface(i, uv, threshold);
        s.albedo = env::pulseColor(base.rgb, wave, saturate(glow));
        s.emission = env::pulseEmission(glow, threshold);
        s.alpha = base.a;
        return s;
    }
};
