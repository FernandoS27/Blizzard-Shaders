// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A cinematic's vertex-animated prop (`igc_prop_def_gbuff_basic_ws_vertex_noise_vat`):
// the world-dyed prop with an HSV shift that TEXCOORD10.y masks, a scaled normal
// map and a constant glow. Its sets start at TEXCOORD8 (TEXCOORD7 carries the VAT's).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvIgcPropVatNoise : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 set0 = i.texcoord8();
        float4 base = d4Sample(albedo, set0.xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord9().zw);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        color = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        float2 uv = mat(StandardTextureUVType) == 0.0 ? set0.xy : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));

        D4Surface s;
        s.albedo = lerp(color, shifted, i.texcoord10().y);
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, i.texcoord9().xy, set0.zw)).x;
        s.normal = float3(mat(IGCNormalIntensity) * n.x, mat(IGCNormalIntensity) * n.y, n.z);
        s.emission = 0.00999999977;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
