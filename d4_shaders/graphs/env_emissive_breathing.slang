// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_emissive_vertanim_breathing`: d4BasicEmissive's
// surface (GlowStatic's glow) without the day/night multiplier, the exposure
// or the specular reflectance; the breathing itself is the vertex program's.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvSceneEmissiveBreathing : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.xy);
        float glow = GlowStatic.glow(d4SharpenedMask(d4Sample(tex86, i.texcoord9().xy).x), i);

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float2 at = float2(saturate(glow), 0.0);
        float3 ramp = d4SampleWith(tex89, gradientSampler, at).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        color = saturate(color * mat(EnvAlbedoBrightness));

        float threshold = d4DitherThreshold(i.position().xy);
        glow = d4DitheredGlow(glow, threshold);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float visible = d4DitherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        D4Surface s;
        s.albedo = d4HelltideDesaturate(color);
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = d4EncodeMetal(d4BoostedMetal(d4Sample(metal, uv).x));
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
        s.emission = glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
