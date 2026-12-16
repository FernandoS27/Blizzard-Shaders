// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_translucent`: the swinging banner's surface
// (EnvPivotSwing) without its emissive colour or alpha test, the translucency
// map on a UV set of its own.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneBasicTranslucent : ID4TranslucentGraph
{
    static float3 dyed(float4 base, D4Interpolants i)
    {
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord10().zw);
        return mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    }

    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().xy;
        float4 base = d4Sample(albedo, uv);
        float3 color = saturate(dyed(base, i) * mat(EnvAlbedoBrightness));
        float threshold = d4DitherThreshold(i.position().xy);
        float glow = 0.0;

        D4Surface s;
        s.albedo = d4HelltideDesaturate(color);
        s.roughness = d4RoughnessLerp(d4Sample(roughness, d4StandardUv(uv, i.texcoord11().xy)).x, mat(EnvRoughnessLerp));
        s.metal = d4BoostedMetal(d4Sample(metal, d4StandardUv(uv, i.texcoord7().xy)).x);
        s.ao = d4Sample(ao, d4AoUv(d4StandardUv(uv, i.texcoord7().zw), i.texcoord8().zw, i.texcoord9().xy)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, d4StandardUv(uv, i.texcoord9().zw)).xy);
        s.emission = d4DitheredGlow(glow, threshold);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float3 color = dyed(d4Sample(albedo, i.texcoord8().xy), i);
        float4 t = d4Sample(tex104, i.texcoord10().xy);
        return d4ThinTranslucency(t, t.a * color * d4TranslucencyTint(t));
    }
};
