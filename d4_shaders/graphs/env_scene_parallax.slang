// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_parallax`: the world-dyed surface on a UV shifted once along
// the view by a height map (tex10), its sets each map's own off the standard
// UV type; no dither, no glow.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneParallax : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float3 tanView = tangentView(-i.viewPosition(), i);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float h = (sampleMap(tex10, uv01.zw).x - mat(BumpOffsetReferencePlane)) * mat(BumpOffsetHeightRatio);
        float2 uv = float2(h * tanView.x * invViewLen + uv01.z, uv01.w - h * tanView.y * invViewLen);
        float4 base = sampleMap(albedo, uv);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv67.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        bool std = mat(StandardTextureUVType) == UvSet.First;

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, std ? uv : uv67.zw).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, std ? uv : uv01.xy).x);
        s.ao = sampleMap(ao, env::occlusionUv(std ? uv : uv23.xy, uv45.xy, uv23.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, std ? uv : uv45.zw).xy);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
