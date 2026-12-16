// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_basic_to_emissive_mult_mask_skinned`: the world-dyed
// surface lerped toward a second albedo (tex13, by ColorLerp and tex14), then
// toward the emissive colour by the actors' fresnel-weighted map (tex201) and
// a burn mask read along a gradient (tex86 at tex201's value). Only the
// fresnel part glows; nothing is dithered out.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvSceneToEmissiveSkinned : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv7 = i.texcoord7(), uv9 = i.texcoord9(), uv10 = i.texcoord10();
        float4 base = sampleMap(albedo, uv7.xy);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv10.xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;

        float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float fresnel = actor::fresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        fresnel = invertBy(fresnel, asSwitch(mat(FresnelInverseEmissive)));
        float m12 = sampleMap(tex12, uv9.zw).x;
        float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
        float burn = saturate(mask1b * 2.0 * sampleMap(tex19, uv9.xy).x);
        float3 burnColor = sampleMap(tex86, sampleMap(tex201, uv7.xy).xx).rgb * burn;
        float edge = sampleMap(tex201, uv7.zw).x * fresnel;
        float emLerp = mat(EmissiveColorLerp) * burnColor.x + edge;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? burnColor : mat(EmissiveColor).xyz;

        color = lerp(color, sampleMap(tex13, uv7.xy).rgb, saturate(mat(ColorLerp) * 2.0 - 1.0 + sampleMap(tex14, uv10.zw).x));
        color = saturate(mat(EnvAlbedoBrightness) * lerp(color, emColor, emLerp));
        float glow = mat(EmissiveTextureMultiplier) * edge * mat(EmissiveMultiplier);
        glow = min(max(glow, 0.0), glow);
        float threshold = ditherThreshold(i.position().xy);
        glow = ditheredGlow(glow, threshold);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv7.xy : float2(0.0, 0.0);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, i.texcoord8().zw, i.texcoord8().xy)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
