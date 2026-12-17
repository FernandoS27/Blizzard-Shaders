// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The barbarian's wrath hair (`hero_hair_barbarianWrath`): the monsters' hair with its
// middle colour from the dyes alone, an emissive colour map laid over the strands by two
// masks, and the coverage dithered against the blue noise.

#include "prelude.slangh"

/// The edge mask's sharpness.
static const float kWrathEdgeSharpness = 4.0;

struct HeroHairWrathUvs
{
    float vertexMask;
    float2 albedo, ao, noise, normal, emissiveMask2, emissiveColor, worldDyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), albedo, ao);
        split(i.texcoord12(), noise, normal);
        split(i.texcoord15(), emissiveMask2, emissiveColor);
        worldDyeMask = i.texcoord17().xy;
    }
};

/// The normal and the noise in TEXCOORD12, the over-colour mask (the albedo's red) and
/// AO in 11, the emissive mask and colour in 15, the fresnel mask in 17's xy.
public struct HeroHairWrath : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        HeroHairWrathUvs uv = HeroHairWrathUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        actor::Blood blood = px.blood();

        // The strands: root to the dyes' middle colour to the tip, over the albedo; the
        // emissive colour over them where both masks are.
        float grad = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float3 hair = lerp(mat(HairRootColor).xyz, hairDyeBytes(8u, 2u) * kByteStep, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, px.uv0.xy);
        float3 emColor = sampleMap(actor::emissiveColorMap, uv.emissiveColor).xyz;
        float3 color = albedoMap.xyz * hair;
        color = saturate(((emColor * mat(ColorIntensity1) - color) * sampleMap(albedo, uv.albedo).x) *
                             saturate(sampleMap(worldDyeMask, uv.worldDyeMask).x) +
                         color);
        color = blood.albedo(color);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float emitted = ((sampleMap(actor::emissiveMask2Map, uv.emissiveMask2).x * emColor.x) *
                         mat(HairEmissiveTextureMultiplier)) *
                        mat(HairEmissiveMultiplier);
        float coverage = (albedoMap.w * i.color0().x) *
                         saturate(abs(dot(px.viewDir, px.geomNormal)) * kWrathEdgeSharpness);
        float noise = hairNoise(uv.noise);

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(blood.roughness(hairRoughness(0.0))));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, hit.emission() + emitted * blood.emissionScale());
        h.surface.visible = true;
        h.surface.alpha = coverage >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        h.strand = hairScreenStrand(hairStrandWeightsUnflowed(noise), normalize(h.surface.viewNormal), tangent, i);
        h.shading = hairShading(kHairReflectanceDefault);
        h.shift = actor::hairShift();
        return h;
    }
};
