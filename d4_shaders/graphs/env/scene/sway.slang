// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertAnim_sway`: the scene's world-dyed surface
// (EnvSceneDyed) whose maps each keep a UV set of their own when the UV type is
// not the standard one.

#include "prelude.slangh"

/// The swaying scenes' sets: env::subUvs on TEXCOORD8-11.
struct SwayLayout
{
    static env::OwnUvs uvs(Interpolants i)
    {
        return env::subUvs(i.texcoord8(), i.texcoord9(), i.texcoord10(), i.texcoord11());
    }
};

public struct EnvSceneDyedSway : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs at = SwayLayout.uvs(i);
        float2 uv = at.maps.albedo;
        float4 base = sampleMap(albedo, uv);
        float3 color = saturate(env::dyedAlbedo(base.rgb, at.maps.dyeMask, i) * mat(EnvAlbedoBrightness));
        bool std = mat(StandardTextureUVType) == UvSet.First;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, std ? uv : at.roughness).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, std ? uv : at.metal).x);
        s.ao = sampleMap(ao, at.maps.occlusion(std ? uv : at.ao)).x;
        s.normal = unpackNormal(sampleMap(normal, std ? uv : at.normal).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
