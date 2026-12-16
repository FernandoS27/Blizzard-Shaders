// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The barbarian's wrath hair (`hero_hair_barbarianWrath`): the monsters' hair with its
// middle colour from the dyes alone, an emissive colour map laid over the strands by two
// masks, and the coverage dithered against the blue noise.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The normal and the noise in TEXCOORD12, the over-colour mask (the albedo's red) and
/// AO in 11, the emissive mask and colour in 15, the fresnel mask in 17's xy.
public struct HeroHairWrath : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 baseRaw = sampleMap(normal, i.texcoord12().zw).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        float ao = sampleMap(ao, i.texcoord11().zw).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0, ao, i.texcoord10().z));
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);

        // The strands: root to the dyes' middle colour to the tip, over the albedo; the
        // emissive colour over them where both masks are.
        float grad = sampleMap(tex96, uv0).x;
        float3 hair = lerp(mat(HairRootColor).xyz, hairDyeBytes(8u, 2u) * 0.00392156886, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, uv0);
        float3 emColor = sampleMap(tex11, i.texcoord15().zw).xyz;
        float3 color = albedoMap.xyz * hair;
        color = saturate(((emColor * mat(ColorIntensity1) - color) * sampleMap(albedo, i.texcoord11().xy).x) *
                             saturate(sampleMap(worldDyeMask, i.texcoord17().xy).x) +
                         color);
        color = blood.albedo(color);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float emitted = ((sampleMap(tex42, i.texcoord15().xy).x * emColor.x) * mat(HairEmissiveTextureMultiplier)) *
                        mat(HairEmissiveMultiplier);
        float coverage = (albedoMap.w * i.color0().x) * saturate(abs(dot(viewDir, geomNormal)) * 4.0);
        float noise = hairNoise(i.texcoord12().xy);

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(blood.roughness(hairRoughness(0.0))));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 hit.emission() + emitted * blood.emissionScale()) /
                             readExposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = coverage >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        h.strand = NpcHairUv2.strand(float2(noise + 0.219520003, noise + 1.0), normalize(h.surface.viewNormal), tangent,
                                     bitangent, i);
        h.shading = hairShading(0.0627451017);
        h.shift = actor::hairShift();
        return h;
    }
};
