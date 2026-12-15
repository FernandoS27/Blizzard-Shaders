// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_parallax`: the world-dyed surface on a UV shifted once along
// the view by a height map (tex10), its sets each map's own off the standard
// UV type; no dither, no glow.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneParallax : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float3 tv = d4TangentView(-i.viewPosition(), i);
        float r = rsqrt(dot(tv, tv));
        float h = (d4Sample(tex10, uv01.zw).x - mat(BumpOffsetReferencePlane)) * mat(BumpOffsetHeightRatio);
        float2 uv = float2(h * tv.x * r + uv01.z, uv01.w - h * tv.y * r);
        float4 base = d4Sample(albedo, uv);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv67.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        bool std = mat(StandardTextureUVType) == 0.0;

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, std ? uv : uv67.zw).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, std ? uv : uv01.xy).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(std ? uv : uv23.xy, uv45.xy, uv23.zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, std ? uv : uv45.zw).xy);
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
