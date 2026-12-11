// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_directional_blend`: the scene's world-dyed surface
// (no HSV shift, no glow), its colour lerped toward layered_directional_color
// where the mapped normal faces the directional vector.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneDirectionalBlend : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        bool standard = mat(StandardTextureUVType) == 0.0;
        float2 uv = uv01.zw;
        float4 base = d4Sample(albedo, uv);
        float3 n = d4UnpackNormal(d4Sample(normal, standard ? uv : uv45.zw).xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv67.xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float3 dir = float3(mat(LayeredDirectionalVectorX), mat(LayeredDirectionalVectorY), mat(LayeredDirectionalVectorZ));
        float w = d4FacingMask(dir, d4ViewToWorld(d4TangentToView(n, i)), mat(LayeredDirectionalBias),
                               mat(LayeredDirectionalPower)) * mat(LayeredDirectionalOpacity);
        color = saturate(lerp(color, mat(LayeredDirectionalColor).xyz, w) * mat(EnvAlbedoBrightness));

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, standard ? uv : uv67.zw).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, standard ? uv : uv01.xy).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(standard ? uv : uv23.xy, uv45.xy, uv23.zw)).x;
        s.normal = n;
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
