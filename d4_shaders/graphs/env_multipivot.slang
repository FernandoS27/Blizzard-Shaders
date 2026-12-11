// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_vertexAnim_multipivot_flutter`: the world-dyed scene
// surface tinted by a strip (tex11) read along the first set's x at its y kept
// to Min..Max, the normal bent towards the world's up.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneMultipivot<S : IPropSets> : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 set0 = S.set0(i), set1 = S.set1(i), strip = i.texcoord7();
        float4 base = d4Sample(albedo, set0.xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), set1.zw);
        float3 tint = d4Sample(tex11, float2(strip.x, min(max(strip.y, mat(Min)), mat(Max)))).rgb;
        float3 color = saturate((tint * (mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb)) * mat(EnvAlbedoBrightness));
        float2 uv = mat(StandardTextureUVType) == 0.0 ? set0.xy : float2(0.0, 0.0);
        float4x4 v = d4View();

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = d4EncodeMetal(saturate(d4Sample(metal, uv).x * 1.20000005));
        s.ao = d4Sample(ao, d4AoUv(uv, set1.xy, set0.zw)).x;
        s.normal = lerp(d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i), float3(v[0].z, v[1].z, v[2].z),
                        mat(EnvNormalLerpToWorldUp));
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
