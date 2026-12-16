// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A cinematic's vertex-animated prop (`igc_prop_def_gbuff_basic_ws_vertex_noise_vat`):
// the world-dyed prop with an HSV shift that TEXCOORD10.y masks, a scaled normal
// map and a constant glow. Its sets start at TEXCOORD8 (TEXCOORD7 carries the VAT's).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvIgcPropVatNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 set0 = i.texcoord8();
        float4 base = sampleMap(albedo, set0.xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord9().zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? set0.xy : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));

        Surface s;
        s.albedo = lerp(color, shifted, i.texcoord10().y);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, i.texcoord9().xy, set0.zw)).x;
        s.normal = float3(mat(IGCNormalIntensity) * n.x, mat(IGCNormalIntensity) * n.y, n.z);
        s.emission = 0.00999999977;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
