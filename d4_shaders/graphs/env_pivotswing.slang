// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The swinging props and banners (`*_def_gbuff_basic_vertanim_pivotswing_*`):
// the banner's world-dyed surface without its HSV shift or alpha map, an
// emissive colour no map drives, and light passing through the cloth.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// No glow: the dye's mask on TEXCOORD11.xy and roughness on TEXCOORD11.zw.
public struct PivotSwingGlow : IBannerGlow
{
    public static float glow(Interpolants i) { return 0.0; }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord11().zw; }
};

public struct EnvPivotSwing : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord8().zw;
        float4 base = sampleMap(albedo, uv);
        float glow = PivotSwingGlow.glow(i);
        float3 color = saturate(env::bannerColor<PivotSwingGlow>(base, glow, i) * mat(EnvAlbedoBrightness));
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, PivotSwingGlow.roughnessUv(i))).x,
                                      mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, i.texcoord8().xy)).x);
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord9().xy), i.texcoord10().xy, i.texcoord9().zw)).x;
        s.normal = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord10().zw)).xy);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = mat(AlphaScalar) * base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::bannerTranslucency(i, i.texcoord8().zw, PivotSwingGlow.dyeMaskUv(i));
    }
};
