// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A cinematic's vertex-animated prop (`igc_prop_def_gbuff_basic_ws_vertex_noise_vat`):
// the world-dyed prop with an HSV shift that TEXCOORD10.y masks, a scaled normal
// map and a constant glow. Its sets start at TEXCOORD8 (TEXCOORD7 carries the VAT's).

#include "prelude.slangh"

/// The props' maps on TEXCOORD8-10 (env::propUvs), the HSV shift's share on 10.y.
public struct VatNoiseUvs
{
    public env::Uvs maps;
    public float shift;

    public __init(Interpolants i)
    {
        maps = env::propUvs(i.texcoord8(), i.texcoord9(), i.texcoord10());
        shift = i.texcoord10().y;
    }
};

public struct EnvIgcPropVatNoise : IGraph
{
    static const float kFaintGlow = 0.01;

    public static Surface evaluate(Interpolants i)
    {
        VatNoiseUvs at = VatNoiseUvs(i);
        float4 base = sampleMap(albedo, at.maps.albedo);
        float3 color = saturate(env::dyedAlbedo(base.rgb, at.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        float2 uv = at.maps.standard();
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));

        Surface s;
        s.albedo = lerp(color, shifted, at.shift);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, at.maps.occlusion(uv)).x;
        s.normal = float3(mat(IGCNormalIntensity) * n.x, mat(IGCNormalIntensity) * n.y, n.z);
        s.emission = kFaintGlow;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
