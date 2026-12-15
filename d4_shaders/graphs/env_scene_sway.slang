// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertAnim_sway`: the scene's world-dyed surface
// (EnvSceneDyed) whose maps each keep a UV set of their own when the UV type is
// not the standard one.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneDyedSway : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10(), uv11 = i.texcoord11();
        float2 uv = uv8.zw;
        float4 base = d4Sample(albedo, uv);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv11.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        bool std = mat(StandardTextureUVType) == 0.0;

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, std ? uv : uv11.zw).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, std ? uv : uv8.xy).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(std ? uv : uv9.xy, uv10.xy, uv9.zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, std ? uv : uv10.zw).xy);
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
