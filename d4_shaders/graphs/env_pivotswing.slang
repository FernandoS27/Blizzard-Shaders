// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The swinging props and banners (`*_def_gbuff_basic_vertanim_pivotswing_*`):
// the banner's world-dyed surface without its HSV shift or alpha map, an
// emissive colour no map drives, and light passing through the cloth.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// No glow: the dye's mask on TEXCOORD11.xy and roughness on TEXCOORD11.zw.
public struct PivotSwingGlow : IBannerGlow
{
    public static float glow(D4Interpolants i) { return 0.0; }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 roughnessUv(D4Interpolants i) { return i.texcoord11().zw; }
};

public struct EnvPivotSwing : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().zw;
        float4 base = d4Sample(albedo, uv);
        float glow = PivotSwingGlow.glow(i);
        float3 color = saturate(d4BannerColor<PivotSwingGlow>(base, glow, i) * mat(EnvAlbedoBrightness));
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, PivotSwingGlow.roughnessUv(i))).x,
                                      mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, d4StandardUv(uv, i.texcoord8().xy)).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord9().xy), i.texcoord10().xy, i.texcoord9().zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord10().zw)).xy);
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = mat(AlphaScalar) * base.a;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        return d4BannerTranslucency(i, i.texcoord8().zw, PivotSwingGlow.dyeMaskUv(i));
    }
};
