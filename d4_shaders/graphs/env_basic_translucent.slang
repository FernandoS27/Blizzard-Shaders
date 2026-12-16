// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_translucent`: the swinging banner's surface
// (EnvPivotSwing) without its emissive colour or alpha test, the translucency
// map on a UV set of its own.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneBasicTranslucent : ITranslucentGraph
{
    static float3 dyed(float4 base, Interpolants i)
    {
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord10().zw);
        return mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    }

    public static Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord8().xy;
        float4 base = sampleMap(albedo, uv);
        float3 color = saturate(dyed(base, i) * mat(EnvAlbedoBrightness));
        float threshold = ditherThreshold(i.position().xy);
        float glow = 0.0;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, env::standardUv(uv, i.texcoord11().xy)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, env::standardUv(uv, i.texcoord7().xy)).x);
        s.ao = sampleMap(ao, env::occlusionUv(env::standardUv(uv, i.texcoord7().zw), i.texcoord8().zw, i.texcoord9().xy)).x;
        s.normal = unpackNormal(sampleMap(normal, env::standardUv(uv, i.texcoord9().zw)).xy);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float3 color = dyed(sampleMap(albedo, i.texcoord8().xy), i);
        float4 t = sampleMap(tex104, i.texcoord10().xy);
        return env::thinTranslucency(t, t.a * color * env::translucencyTint(t));
    }
};
