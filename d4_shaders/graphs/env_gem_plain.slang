// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_gem_chargeable` and the VAT gems: EnvGem's faceted colour
// from the normal map alone, glowing by its fresnel and a gradient down the
// view normal; no highlight, the light passing through in the gem's colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The one UV set: the normal map on xy, the roughness on zw.
public interface IGemPlainSet
{
    static float4 uv(D4Interpolants i);
}

public struct GemPlainAt7 : IGemPlainSet
{
    public static float4 uv(D4Interpolants i) { return i.texcoord7(); }
};

/// The VAT's sets take 7-9.
public struct GemPlainAt10 : IGemPlainSet
{
    public static float4 uv(D4Interpolants i) { return i.texcoord10(); }
};

public struct EnvGemPlain<S : IGemPlainSet> : ID4ViewTranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv = S.uv(i);
        float3 nt = d4UnpackNormal(d4Sample(normal, uv.xy).xy);
        float3 facet = floor(nt * mat(QuantizeValue)) / mat(QuantizeValue);
        float3 n = d4TangentToView(nt, i);

        float3 vd = normalize(-i.viewPosition());
        float d = dot(normalize(vd), normalize(d4TangentToView(facet, i)));
        float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        float fresnel = saturate(exp2(log2((1.0 - d) - (abs(d) - d) * doubleSided) * mat(FresnelPower)) * mat(FresnelSlope));
        float down = saturate(0.5 - n.y * 0.5);
        float gradient = saturate(exp2(log2(down) * mat(GemGradientPower)) * mat(GemGradientSlope));

        float3 gem = saturate((mat(GemTranslucencyColor).xyz * fresnel + (fresnel * 0.0200000014) * (1.0 - down)) +
                              mat(GemColor).xyz);
        float rough = mat(GemUseRoughnessTexture) > 0.5 ? d4Sample(roughness, uv.zw).x * mat(GemRoughnessMult)
                                                         : mat(GemRoughnessMult);

        D4Surface s;
        s.albedo = gem;
        s.roughness = rough;
        s.metal = round(mat(GemSpecularReflectance) * 31.0) * 0.00392156886 + 0.501960814;
        s.ao = 1.0;
        s.normal = n;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * (gradient + fresnel);
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4ClearLight(mat(GemTranslucencyColor).xyz);
    }
};
