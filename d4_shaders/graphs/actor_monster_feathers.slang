// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_feathers`: `monster_hair`'s strands with the hair's gradient blended onto
// the albedo under a colour mask, an emissive mask and colour, the flow map and a
// roughness map; the coverage brightened by the material.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// "Color Blend Mode" of the gradient @p gradient over the albedo @p albedo: 1 soft light, 2 overlay,
/// else hard light.
float feathersBlend(float gradient, float albedo)
{
    float multiply = (gradient * 2.0) * albedo;
    float screen = 1.0 - ((1.0 - gradient) * 2.0) * (1.0 - albedo);
    float hard = albedo > 0.5 ? screen : multiply;
    float mode = mat(ColorBlendMode);
    if (mode == ColorBlend.HardLight)
        return hard;
    if (mode == ColorBlend.SoftLight)
    {
        float d = gradient > 0.25 ? sqrt(gradient) : ((gradient * 16.0 - 12.0) * gradient + 4.0) * gradient;
        return (albedo > 0.5 ? (d - gradient) * (albedo * 2.0 - 1.0) : -((gradient * (1.0 - gradient)) * (1.0 - albedo * 2.0))) + gradient;
    }
    if (mode == ColorBlend.Overlay)
        return gradient > 0.5 ? screen : multiply;
    return hard;
}

public struct MonsterFeathers : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float grad = sampleMap(tex96, uv0).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));

        float2 baseRaw = sampleMap(normal, uv0).xy * 2.0;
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
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));

        float4 albedoMap = sampleMap(albedo, i.texcoord11().xy);
        float3 blended = float3(feathersBlend(hair.x, albedoMap.x), feathersBlend(hair.y, albedoMap.y),
                                feathersBlend(hair.z, albedoMap.z));
        float3 color = lerp(albedoMap.xyz, blended, sampleMap(tex93, i.texcoord12().zw).x * mat(ColorMaskMultiplier));
        float emMask = sampleMap(tex86, i.texcoord13().zw).x;
        color = npcHairEmissiveTint(color, emMask, i.texcoord13().xy);
        color = blood.albedo(color);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float em = npcHairEmissive(emMask) * blood.emissionScale();

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        float rough = blood.roughness(hairRoughness(sampleMap(roughness, i.texcoord14().xy).x));
        h.surface.roughness = frost.roughness(wet.hairSmoothed(rough));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (hit.emission() + glow) + em) /
                             readExposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(((albedoMap.w * i.color0().x) * saturate(abs(dot(viewDir, geomNormal)) * 10.0)) *
                                         mat(AlphaBrightnessGlobal),
                                     i.position().xy);
        h.strand = NpcHairUv2.strand(hairStrandWeights(i.texcoord12().xy, uv0), normalize(h.surface.viewNormal), tangent,
                                     bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
