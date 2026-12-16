// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_directional_blend`: the scene's world-dyed surface
// (no HSV shift, no glow), its colour lerped toward layered_directional_color
// where the mapped normal faces the directional vector.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneDirectionalBlend : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        bool standard = mat(StandardTextureUVType) == UvSet.First;
        float2 uv = uv01.zw;
        float4 base = sampleMap(albedo, uv);
        float3 n = unpackNormal(sampleMap(normal, standard ? uv : uv45.zw).xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv67.xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float w = env::directionalAmount(viewToWorld(tangentToView(n, i)));
        color = saturate(lerp(color, mat(LayeredDirectionalColor).xyz, w) * mat(EnvAlbedoBrightness));

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, standard ? uv : uv67.zw).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, standard ? uv : uv01.xy).x);
        s.ao = sampleMap(ao, env::occlusionUv(standard ? uv : uv23.xy, uv45.xy, uv23.zw)).x;
        s.normal = n;
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
