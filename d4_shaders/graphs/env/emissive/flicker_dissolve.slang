// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_basic_emissive_flicker_dissolve`: the world-dyed props'
// surface with a flickering emissive map, under the props' dissolve and its
// edge; no hit flash, no exposure. RT2.y carries the specular level.

#include "prelude.slangh"
__include "graphs/env/blend_dir/dissolve";

/// The flickering dissolve's sets: the props' maps on TEXCOORD9-11 with the dissolve's
/// map on 10.zw, the dye's mask on 11.xy and the glow on 11.zw; the flicker's phase on 12.x.
struct FlickerDissolveUvs
{
    env::Uvs maps;
    float2 dissolve;
    float flickerPhase;

    __init(Interpolants i)
    {
        split(i.texcoord9(), maps.albedo, maps.aoSecond);
        split(i.texcoord10(), maps.aoThird, dissolve);
        split(i.texcoord11(), maps.dyeMask, maps.emissive);
        flickerPhase = i.texcoord12().x;
    }
};

public struct EnvPropFlickerDissolve : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        FlickerDissolveUvs at = FlickerDissolveUvs(i);
        float4 base = sampleMap(albedo, at.maps.albedo);
        env::Dissolve d = env::dissolveCentred(i, at.dissolve);
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (d.progress - d.value));

        float mask = env::sharpenedMask(sampleMap(emissiveMaskMap, at.maps.emissive).x);
        float glow = mask * (mat(EnvEmissiveMultiplier) + mask * env::flicker(at.flickerPhase));
        float threshold = ditherThreshold(i.position().xy);
        glow = ditheredGlow(glow, threshold);
        bool edgeOn = matOn(UseDissolveEdge);

        float3 color = saturate(env::dyedAlbedo(base.rgb, at.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        float2 uv = at.maps.standard();
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetalOver(boostedMetal(sampleMap(metal, uv).x), mat(SpecularReflectance));
        s.ao = sampleMap(ao, at.maps.occlusion(uv)).x;
        s.normal = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        s.emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + glow : glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence)) * keep;
        s.alpha = keep;
        return s;
    }
};
