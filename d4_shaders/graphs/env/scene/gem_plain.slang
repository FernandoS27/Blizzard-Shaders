// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_gem_chargeable` and the VAT gems: EnvGem's faceted colour
// from the normal map alone, glowing by its fresnel and a gradient down the
// view normal; no highlight, the light passing through in the gem's colour.

#include "prelude.slangh"
__include "graphs/env/scene/variants";

/// The plain gem's two maps.
public struct GemPlainUvs
{
    public float2 normal, roughness;
    public __init(float4 set) { split(set, normal, roughness); }

    public static GemPlainUvs at7(Interpolants i) { return GemPlainUvs(i.texcoord7()); }
    public static GemPlainUvs at10(Interpolants i) { return GemPlainUvs(i.texcoord10()); }
}

/// The one UV set: the normal map on xy, the roughness on zw.
public interface IGemPlainSet
{
    static GemPlainUvs uvs(Interpolants i);
}

public struct GemPlainAt7 : IGemPlainSet
{
    public static GemPlainUvs uvs(Interpolants i) { return GemPlainUvs.at7(i); }
};

/// The VAT's sets take 7-9.
public struct GemPlainAt10 : IGemPlainSet
{
    public static GemPlainUvs uvs(Interpolants i) { return GemPlainUvs.at10(i); }
};

public struct EnvGemPlain<S : IGemPlainSet> : IViewTranslucentGraph
{
    /// 128/255, the G-buffer's half byte above the specular's low five bits.
    static const float kSpecularHalf = 0.5019608;

    public static Surface evaluate(Interpolants i)
    {
        GemPlainUvs uv = S.uvs(i);
        float3 nt = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 facet = floor(nt * mat(QuantizeValue)) / mat(QuantizeValue);
        float3 n = tangentToView(nt, i);

        float3 viewDir = normalize(-i.viewPosition());
        float d = dot(normalize(viewDir), normalize(tangentToView(facet, i)));
        float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
        float fresnel = saturate(powExp2((1.0 - d) - (abs(d) - d) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
        float down = saturate(0.5 - n.y * 0.5);
        float gradient = saturate(powExp2(down, mat(GemGradientPower)) * mat(GemGradientSlope));

        float3 gem = saturate((mat(GemTranslucencyColor).xyz * fresnel + (fresnel * env::kGemFresnelGlow) * (1.0 - down)) +
                              mat(GemColor).xyz);
        float rough = matOn(GemUseRoughnessTexture) ? sampleMap(roughness, uv.roughness).x * mat(GemRoughnessMult)
                                                         : mat(GemRoughnessMult);

        Surface s;
        s.albedo = gem;
        s.roughness = rough;
        s.metal = gbuffer::byteLow5(mat(GemSpecularReflectance)) + kSpecularHalf;
        s.ao = 1.0;
        s.normal = n;
        s.emission = inverseExposure() * (gradient + fresnel);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::clearLight(mat(GemTranslucencyColor).xyz);
    }
};
