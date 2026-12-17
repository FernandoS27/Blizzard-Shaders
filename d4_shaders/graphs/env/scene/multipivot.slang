// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertexAnim_multipivot_flutter`: the world-dyed scene
// surface tinted by a strip (tex11) read along the first set's x at its y kept
// to Min..Max, the normal bent towards the world's up.

#include "prelude.slangh"

/// The pivots' colour strip's place, on TEXCOORD7.
struct MultipivotLayout
{
    static float2 strip(Interpolants i) { return i.texcoord7().xy; }
};

public struct EnvSceneMultipivot<S : IPropLayout> : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs at = S.uvs(i);
        float2 strip = MultipivotLayout.strip(i);
        float4 base = sampleMap(albedo, at.albedo);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), at.dyeMask);
        float3 tint = sampleMap(env::stripColorMap, float2(strip.x, min(max(strip.y, mat(Min)), mat(Max)))).rgb;
        float3 color = saturate((tint * (matOn(EnvWorldDyeActive) ? dyed : base.rgb)) * mat(EnvAlbedoBrightness));
        float2 uv = at.standard();
        float4x4 v = scene::view();

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetal(boostedMetal(sampleMap(metal, uv).x));
        s.ao = sampleMap(ao, at.occlusion(uv)).x;
        s.normal = lerp(tangentToView(unpackNormal(sampleMap(normal, uv).xy), i), float3(v[0].z, v[1].z, v[2].z),
                        mat(EnvNormalLerpToWorldUp));
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
