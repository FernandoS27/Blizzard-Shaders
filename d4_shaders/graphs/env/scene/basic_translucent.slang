// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_translucent`: the swinging banner's surface
// (EnvPivotSwing) without its emissive colour or alpha test, the translucency
// map on a UV set of its own.

#include "prelude.slangh"

/// The translucent scenes' sets on TEXCOORD7-11.
public struct SceneTranslucentLayout
{
    public static env::SceneTranslucentUvs uvs(Interpolants i)
    {
        return env::sceneTranslucentUvs(i.texcoord7(), i.texcoord8(), i.texcoord9(), i.texcoord10(), i.texcoord11());
    }
};

public struct EnvSceneBasicTranslucent : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = SceneTranslucentLayout.uvs(i).own;
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = saturate(env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        float threshold = ditherThreshold(i.position().xy);
        float glow = 0.0;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::SceneTranslucentUvs uv = SceneTranslucentLayout.uvs(i);
        float3 color = env::dyedAlbedo(sampleMap(albedo, uv.own.maps.albedo).rgb, uv.own.maps.dyeMask, i);
        float4 t = sampleMap(env::translucencyMap, uv.translucency);
        return env::thinTranslucency(t, t.a * color * env::translucencyTint(t));
    }
};
