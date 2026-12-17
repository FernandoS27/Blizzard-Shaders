// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_iridescence`: the scene's world-dyed surface whose
// colour turns iridescent in a fresnel band: the hue turned and the
// saturation capped (or a gradient's colour laid on, IridescentColorType 1)
// by the band's strength where the dye's mask says.

#include "prelude.slangh"

public struct EnvSceneIridescence : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs at = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, at.albedo);
        float2 uv = at.standard();
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float band = env::iridescentBand(n, i);

        float3 color = env::dyedAlbedo(base.rgb, at.dyeMask, i);
        float k = mat(IridescenceIntensity) * mat(IridescentFresnelSlope) * band * sampleMap(worldDyeMask, at.dyeMask).x;
        float3 hsv = rgbToHsv(color);
        float saturation = lerp(hsv.y, min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)), k);
        float3 turned = hsvToRgb(float3(frac(hsv.x + k), saturation, hsv.z));
        float g = mat(IridescentColorGradientBoost) * k;
        float3 ramp = sampleMapWith(env::gradientMap, gradientSampler, float2(g, g)).rgb;
        color = mat(IridescentColorType) == IridescentColor.Ramp ? lerp(color, ramp, k) : turned;
        color = saturate(color * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, at.occlusion(uv)).x;
        s.normal = n;
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
