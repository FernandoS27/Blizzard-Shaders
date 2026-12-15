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

#define mat(name) D4_MAT_##name

public struct EnvSceneToEmissiveSkinned : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv7 = i.texcoord7(), uv9 = i.texcoord9(), uv10 = i.texcoord10();
        float4 base = d4Sample(albedo, uv7.xy);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv10.xy);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;

        float d = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float fresnel = d4ActorFresnel(d, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        fresnel = saturate(ceil(mat(FresnelInverseEmissive))) * (fresnel * -2.0 + 1.0) + fresnel;
        float m12 = d4Sample(tex12, uv9.zw).x;
        float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
        float burn = saturate(mask1b * 2.0 * d4Sample(tex19, uv9.xy).x);
        float3 burnColor = d4Sample(tex86, d4Sample(tex201, uv7.xy).xx).rgb * burn;
        float edge = d4Sample(tex201, uv7.zw).x * fresnel;
        float emLerp = mat(EmissiveColorLerp) * burnColor.x + edge;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? burnColor : mat(EmissiveColor).xyz;

        color = lerp(color, d4Sample(tex13, uv7.xy).rgb, saturate(mat(ColorLerp) * 2.0 - 1.0 + d4Sample(tex14, uv10.zw).x));
        color = saturate(mat(EnvAlbedoBrightness) * lerp(color, emColor, emLerp));
        float glow = mat(EmissiveTextureMultiplier) * edge * mat(EmissiveMultiplier);
        glow = min(max(glow, 0.0), glow);
        float threshold = d4DitherThreshold(i.position().xy);
        glow = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv7.xy : float2(0.0, 0.0);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, i.texcoord8().zw, i.texcoord8().xy)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};
