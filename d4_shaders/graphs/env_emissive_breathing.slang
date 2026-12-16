// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_emissive_vertanim_breathing`: env::basicEmissive's
// surface (GlowStatic's glow) without the day/night multiplier, the exposure
// or the specular reflectance; the breathing itself is the vertex program's.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneEmissiveBreathing : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);
        float glow = GlowStatic.glow(env::sharpenedMask(sampleMap(tex86, i.texcoord9().xy).x), i);

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv23.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float2 at = float2(saturate(glow), 0.0);
        float3 ramp = sampleMapWith(tex89, gradientSampler, at).xyz;
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        color = saturate(color * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        glow = ditheredGlow(glow, threshold);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = gbuffer::encodeMetal(boostedMetal(sampleMap(metal, uv).x));
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        s.emission = glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
