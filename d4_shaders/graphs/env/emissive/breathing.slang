// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_emissive_vertanim_breathing`: env::basicEmissive's
// surface (GlowStatic's glow) without the day/night multiplier, the exposure
// or the specular reflectance; the breathing itself is the vertex program's.

#include "prelude.slangh"
__include "graphs/env/emissive/emissive";

public struct EnvSceneEmissiveBreathing : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs at = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, at.albedo);
        float glow = GlowStatic.glow(env::sharpenedMask(sampleMap(emissiveMaskMap, at.emissive).x), i);

        float3 color = env::dyedAlbedo(base.rgb, at.dyeMask, i);
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        color = saturate(color * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        glow = ditheredGlow(glow, threshold);
        float2 uv = at.standard();
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetal(boostedMetal(sampleMap(metal, uv).x));
        s.ao = sampleMap(ao, at.occlusion(uv)).x;
        s.normal = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        s.emission = glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
