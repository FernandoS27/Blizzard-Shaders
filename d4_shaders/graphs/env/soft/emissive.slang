// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_basic_emissive`: fork S1's emissive soft prop (graphs/env/soft_basic/
// emissive.slang) without the props' hit flash.

#include "prelude.slangh"
__include "graphs/env/soft_basic/emissive";

/// EnvSoftPropEmissive's surface, no hit flash: its glow colours the albedo alone.
public struct EnvSoftSceneEmissive : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        SoftEmissiveUvs uv = SoftEmissiveUvs.at7(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float mask = saturate(sampleMap(env::emissiveMask2Map, uv.secondMask).x * 2.0 * sampleMap(env::glowMaskMap, uv.mask).x);
        float glow = saturate(mask * mat(EnvEmissiveMultiplier) * sampleMap(emissiveMaskMap, uv.maps.emissive).x);

        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(glow, 0.0)).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * glow);

        float2 mapsUv = uv.maps.standard();
        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = env::softPlainAlbedo(color);
        s.roughness = roughnessLerp(sampleMap(roughness, mapsUv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, mapsUv).x);
        s.ao = 1.0;
        s.normal = unpackNormal(sampleMap(normal, mapsUv).xy);
        s.emission = 0.0;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
