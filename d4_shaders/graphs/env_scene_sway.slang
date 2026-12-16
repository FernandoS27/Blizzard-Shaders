// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertAnim_sway`: the scene's world-dyed surface
// (EnvSceneDyed) whose maps each keep a UV set of their own when the UV type is
// not the standard one.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneDyedSway : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11();
        float2 uv = uv8.zw;
        float4 base = sampleMap(albedo, uv);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv11.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        bool std = mat(StandardTextureUVType) == UvSet.First;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, std ? uv : uv11.zw).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, std ? uv : uv8.xy).x);
        s.ao = sampleMap(ao, env::occlusionUv(std ? uv : uv9.xy, uv10.xy, uv9.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, std ? uv : uv10.zw).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
