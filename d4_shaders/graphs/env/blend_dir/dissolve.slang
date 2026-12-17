// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_blenddir_dissolve`: the directional blend (world dye, no
// HSV shift, no hit flash) under the props' dissolve and its edge.

#include "prelude.slangh"
__include "graphs/env/blend_dir/blend_dir";

/// EnvBlendDir's sets on TEXCOORD9-11, but the dissolve takes 11.xy and moves the
/// dye's mask to 11.zw.
public struct BlendDirDissolveLayout
{
    public static BlendDirLayout uvs(Interpolants i)
    {
        BlendDirLayout u = BlendDirLayout.at(i.texcoord9(), i.texcoord10(), i.texcoord11());
        u.maps.dyeMask = i.texcoord11().zw;
        return u;
    }

    public static float2 dissolveUv(Interpolants i) { return i.texcoord11().xy; }
};

public struct EnvPropBlendDirDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BlendDirLayout uv = BlendDirDissolveLayout.uvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 n = unpackNormal(sampleMap(normal, uv.maps.albedo).xy);
        env::BlendLayer layer = env::blendLayer(uv.layer);
        float blend = env::blendDirWeight(n, layer.albedo.w, i);
        env::Dissolve d = env::dissolveCentred(i, BlendDirDissolveLayout.dissolveUv(i));
        float keep = d.value < d.progress ? 1.0 : 0.0;
        float edge = saturate((d.progress - d.value) * mat(DissolveEdgeHarshness));

        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        color = saturate(lerp(color, layer.albedo.rgb, blend) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        float3 edgeColor = env::dissolveEdgeColor(edge);

        bool edgeOn = matOn(UseDissolveEdge);
        float threshold = ditherThreshold(i.position().xy);
        float faint = threshold <= 0.0 ? kGlowFloor : 0.0;
        float emission = edgeOn ? mat(DissolveEmissiveIntensity) * (1.0 - edge) + faint : faint;

        Surface s;
        s.albedo = edgeOn ? lerp(edgeColor, color, edge) : color;
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv.maps.albedo).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv.maps.albedo).x, layer.metal, blend));
        s.ao = lerp(sampleMap(ao, uv.maps.occlusion(uv.maps.albedo)).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = matOn(ExposureCompensationEnabled) ? unexposed(emission) : emission;
        s.coverage = ditherVisible(i, threshold) * keep;
        s.alpha = lerp(1.0, base.a, mat(EnvColorTextureAlphaInfluence)) * keep;
        return s;
    }
};
