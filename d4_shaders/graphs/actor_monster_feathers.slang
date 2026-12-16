// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_feathers`: `monster_hair`'s strands with the hair's gradient blended onto
// the albedo under a colour mask, an emissive mask and colour, the flow map and a
// roughness map; the coverage brightened by the material.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// "Color Blend Mode" of the gradient @p gradient over the albedo @p albedo: 1 soft light, 2 overlay,
/// else hard light.
float feathersBlend(float gradient, float albedo)
{
    float multiply = (gradient * 2.0) * albedo;
    float screen = 1.0 - ((1.0 - gradient) * 2.0) * (1.0 - albedo);
    float hard = albedo > 0.5 ? screen : multiply;
    float mode = mat(ColorBlendMode);
    if (mode == 0.0)
        return hard;
    if (mode == 1.0)
    {
        float d = gradient > 0.25 ? sqrt(gradient) : ((gradient * 16.0 - 12.0) * gradient + 4.0) * gradient;
        return (albedo > 0.5 ? (d - gradient) * (albedo * 2.0 - 1.0) : -((gradient * (1.0 - gradient)) * (1.0 - albedo * 2.0))) + gradient;
    }
    if (mode == 2.0)
        return gradient > 0.5 ? screen : multiply;
    return hard;
}

public struct MonsterFeathers : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, d4SmoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, d4SmoothCurve(saturate((grad - 0.5) * 2.0)));

        float2 nbRaw = d4Sample(normal, uv0).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float ao = d4Sample(ao, i.texcoord11().zw).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float4 albedoMap = d4Sample(albedo, i.texcoord11().xy);
        float3 blended = float3(feathersBlend(hair.x, albedoMap.x), feathersBlend(hair.y, albedoMap.y),
                                feathersBlend(hair.z, albedoMap.z));
        float3 color = lerp(albedoMap.xyz, blended, d4Sample(tex93, i.texcoord12().zw).x * mat(ColorMaskMultiplier));
        float emMask = d4Sample(tex86, i.texcoord13().zw).x;
        color = npcHairEmissiveTint(color, emMask, i.texcoord13().xy);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4HairWetFrosted(color, wet, frost);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float em = npcHairEmissive(emMask) * d4BloodEmissionScale(blood);

        D4ActorHair h;
        h.surface.albedo = d4DarkenAndHighlight(color, death, highlight);
        float rough = d4BloodiedRoughness(hairRoughness(d4Sample(roughness, i.texcoord14().xy).x), blood);
        h.surface.roughness = d4FrostedRoughness(d4WetHairRoughness(rough, wet), frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (hit.emission() + glow) + em) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(((albedoMap.w * i.color0().x) * saturate(abs(dot(vd, g)) * 10.0)) *
                                         mat(AlphaBrightnessGlobal),
                                     i.position().xy);
        h.strand = NpcHairUv2.strand(hairStrandWeights(i.texcoord12().xy, uv0), normalize(h.surface.viewNormal), t,
                                     bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = d4HairShift();
        return h;
    }
};
