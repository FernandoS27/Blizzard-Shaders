// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_emissive_pulseVertically`: the props' pulsing glow whose
// wave is a band sweeping along the object's bounds (TEXCOORD7, the object
// position) instead of a cosine.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The band, Env Pulse Mask Width wide, sweeping the bounds' axis
/// (Gradient Masking Direction) at Speed, sharpened by Env Pulse Mask Power.
float d4VerticalPulse(float4 objectPos)
{
    float width = mat(EnvPulseMaskWidth);
    float front = frac(d4Time() * mat(Speed)) * (width * 2.0 + 1.0) - width;
    float axis = mat(GradientMaskingDirection);
    float h = axis == 0.0 ? d4BoundsAt(objectPos, 0) : (axis == 1.0 ? d4BoundsAt(objectPos, 1) : d4BoundsAt(objectPos, 2));
    float lead = saturate((h - front) / width);
    float trail = saturate(((width - front) + h) / width);
    float band = (trail * trail) * (3.0 - trail * 2.0) - (lead * lead) * (3.0 - lead * 2.0);
    return pow(band, mat(EnvPulseMaskPower));
}

public struct EnvPropPulseVertical : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float4 base = d4Sample(albedo, uv);
        float wave = d4VerticalPulse(i.texcoord7());
        float glow = d4SharpenedMask(d4Sample(tex86, uv).x) *
                     (mat(EmissiveMin) + wave * d4PulseNoise(i.texcoord8().xy)) * mat(EmissiveMultiplier);
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s = d4PulseSurface(i, uv, threshold);
        s.albedo = d4PulseColor(base.rgb, wave, saturate(glow));
        s.emission = d4PulseEmission(glow, threshold);
        s.alpha = base.a;
        d4PropHitFlashOn(s, i);
        return s;
    }
};

/// `scene_def_gbuff_emissive_pulseVertically`: the same band without the hit
/// flash, the glow's factors in the scene's order.
public struct EnvScenePulseVertical : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord9().xy;
        float4 base = d4Sample(albedo, uv);
        float wave = d4VerticalPulse(i.texcoord7());
        float glow = mat(EmissiveMultiplier) * (mat(EmissiveMin) + wave * d4PulseNoise(i.texcoord8().xy)) *
                     d4SharpenedMask(d4Sample(tex86, uv).x);
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s = d4PulseSurface(i, uv, threshold);
        s.albedo = d4PulseColor(base.rgb, wave, saturate(glow));
        s.emission = d4PulseEmission(glow, threshold);
        s.alpha = base.a;
        return s;
    }
};
