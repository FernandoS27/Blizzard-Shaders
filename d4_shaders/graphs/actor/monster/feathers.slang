// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_feathers`: `monster_hair`'s strands with the hair's gradient blended onto
// the albedo under a colour mask, an emissive mask and colour, the flow map and a
// roughness map; the coverage brightened by the material.

#include "prelude.slangh"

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
        float d = gradient > 0.25 ? sqrt(gradient) : ((gradient * 16.0 - 12.0) * gradient + 4.0) * gradient; // formula
        return (albedo > 0.5 ? (d - gradient) * toSigned(albedo) :
                -((gradient * (1.0 - gradient)) * (1.0 - albedo * 2.0))) + gradient;
    }
    if (mode == ColorBlend.Overlay)
        return gradient > 0.5 ? screen : multiply;
    return hard;
}

struct MonsterFeathersUvs
{
    float vertexMask;
    float2 albedo, ao, noise, colorMask, emissiveColor, emissiveMask, roughness;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), albedo, ao);
        split(i.texcoord12(), noise, colorMask);
        split(i.texcoord13(), emissiveColor, emissiveMask);
        roughness = i.texcoord14().xy;
    }
};

public struct MonsterFeathers : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        MonsterFeathersUvs uv = MonsterFeathersUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float grad = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));

        float2 baseRaw = sampleMap(normal, px.uv0.xy).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        actor::Blood blood = px.blood();
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 blended = float3(feathersBlend(hair.x, albedoMap.x), feathersBlend(hair.y, albedoMap.y),
                                feathersBlend(hair.z, albedoMap.z));
        float3 color = lerp(albedoMap.xyz, blended, sampleMap(actor::colorMaskMap, uv.colorMask).x *
                            mat(ColorMaskMultiplier));
        float emMask = sampleMap(emissiveMaskMap, uv.emissiveMask).x;
        color = npcHairEmissiveTint(color, emMask, uv.emissiveColor);
        color = blood.albedo(color);
        color = rim.over(color);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float em = npcHairEmissive(emMask) * blood.emissionScale();

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        float rough = blood.roughness(hairRoughness(sampleMap(roughness, uv.roughness).x));
        h.surface.roughness = frost.roughness(wet.hairSmoothed(rough));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, (hit.emission() + rim.glow) + em);
        h.surface.visible = true;
        h.surface.alpha =
            hairDither(((albedoMap.w * i.color0().x) *
                        saturate(abs(dot(px.viewDir, px.geomNormal)) * kHairEdgeSharpness)) *
                       mat(AlphaBrightnessGlobal), i.position().xy);
        h.strand = hairScreenStrand(hairStrandWeights(uv.noise, px.uv0.xy), normalize(h.surface.viewNormal),
                                    tangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
