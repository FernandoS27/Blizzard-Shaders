// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertexAnim_multipivot_flutter`: the world-dyed scene
// surface tinted by a strip (tex11) read along the first set's x at its y kept
// to Min..Max, the normal bent towards the world's up.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneMultipivot<S : IPropSets> : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 set0 = S.set0(i), set1 = S.set1(i), strip = i.texcoord7();
        float4 base = sampleMap(albedo, set0.xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), set1.zw);
        float3 tint = sampleMap(tex11, float2(strip.x, min(max(strip.y, mat(Min)), mat(Max)))).rgb;
        float3 color = saturate((tint * (mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb)) * mat(EnvAlbedoBrightness));
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? set0.xy : float2(0.0, 0.0);
        float4x4 v = scene::view();

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetal(boostedMetal(sampleMap(metal, uv).x));
        s.ao = sampleMap(ao, env::occlusionUv(uv, set1.xy, set0.zw)).x;
        s.normal = lerp(tangentToView(unpackNormal(sampleMap(normal, uv).xy), i), float3(v[0].z, v[1].z, v[2].z),
                        mat(EnvNormalLerpToWorldUp));
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
