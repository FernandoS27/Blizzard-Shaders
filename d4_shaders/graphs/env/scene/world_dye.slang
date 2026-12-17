// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's standard surface (`scene_def_gbuff_basic` and its
// alpha-test, two-sided and UV-scale variants).

#include "prelude.slangh"

/// The albedo takes the world dye where the surface faces the dye's direction,
/// then Helltide's desaturation, then an HSV shift masked by the albedo's alpha.
/// The vertex fade dithers the surface out against the blue noise.
public struct EnvWorldDyeHsv : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 world = worldPosition(i);
        float3 worldNormal = viewToWorld(i.viewNormal());
        env::Uvs at = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, at.albedo);

        float3 dyed = env::worldDyed(base.rgb, world, worldNormal, at.dyeMask);
        float3 color = saturate((matOn(EnvWorldDyeActive) ? dyed : base.rgb) * mat(EnvAlbedoBrightness));

        color = helltideDesaturate(color);

        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        color = lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask)));

        float2 uv = at.standard();
        float2 aoUv = at.occlusion(uv);

        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, aoUv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
