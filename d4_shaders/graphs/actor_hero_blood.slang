// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing blood (`hero_opaque_bloodFlow` and its alpha test): a blood
// layer dragged along a flow map and distorted, its colour and normal over the base
// where the blood mask is; an iridescence turning the albedo's hue, or a gradient
// ramp over it; and the hero's dyes, detail normals, frost, blood and hit flash.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex rows of the transforms (the translator's, as read): the emissive colour
// map's, and the blood layer's colour (15), normal (51), flow (88) and noise (105).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif
#ifndef D4_MATTEX_BLOOD_COLOR
#define D4_MATTEX_BLOOD_COLOR 0
#endif
#ifndef D4_MATTEX_BLOOD_NORMAL
#define D4_MATTEX_BLOOD_NORMAL 0
#endif
#ifndef D4_MATTEX_BLOOD_FLOW
#define D4_MATTEX_BLOOD_FLOW 0
#endif
#ifndef D4_MATTEX_BLOOD_NOISE
#define D4_MATTEX_BLOOD_NOISE 0
#endif

// The blood layer's colour (15) and normal (51).
#ifdef D4_VK_BINDINGS
#define D4_BLOOD_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_BLOOD_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex15
#define D4_T_tex15 t0
#endif
#ifndef D4_T_tex51
#define D4_T_tex51 t0
#endif
D4_BLOOD_ROLE(15)
D4_BLOOD_ROLE(51)

/// The blood layer's UV by ChrGlobalUVType: the first set (0), the second (2) or
/// around the bounds (1).
float2 bloodLayerUv(float4 obj, float4 uv0)
{
    float type = mat(ChrGlobalUVType);
    if (type == 0.0)
        return uv0.xy;
    if (type == 2.0)
        return uv0.zw;
    if (type == 1.0)
        return float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
    return uv0.xy;
}

/// The blood normal's UV: its transform's linear part of @p uv, the offset added to the
/// distorted layer UV first.
float2 bloodNormalUv(float2 uv, float2 layerUv)
{
    float4 row0 = gMatTex[D4_MATTEX_BLOOD_NORMAL], row1 = gMatTex[D4_MATTEX_BLOOD_NORMAL + 1];
    return float2((row0.w + layerUv.x) + mad(row0.y, uv.y, row0.x * uv.x),
                  (row1.w + layerUv.y) + mad(row1.y, uv.y, row1.x * uv.x));
}

/// Where a blood flow variant's UV sets sit.
public interface IHeroBloodLayout
{
    /// Metal (xy) and albedo (zw); the normal (xy) and AO (zw).
    static float4 baseUvs(D4Interpolants i);
    static float4 normalAoUvs(D4Interpolants i);
    /// The detail sets 1 (xy) and 2 (zw); 3 (xy) and the dye mask (zw).
    static float4 detailUvs(D4Interpolants i);
    static float4 detailUvs2(D4Interpolants i);
    /// The emissive map (xy) and its colour map (zw).
    static float4 emissiveUvs(D4Interpolants i);
    static float2 iridescenceMaskUv(D4Interpolants i);
    static float2 emissiveMaskUv(float4 uv0);
    /// The blood normal's UV before its transform, scrolled by @p scroll.
    static float2 bloodNormalUv(float4 uv0, float scroll);
}

/// Metal on TEXCOORD12's zw, albedo on 13's xy, the normal and AO on 14's xy, the detail
/// sets on 14's zw, 15's xy and 16's xy (the dye mask on 15's zw), the emissive map on
/// 17's zw, its colour on 18's xy and the iridescence mask on 18's zw; the blood normal
/// scrolls between the two UV sets.
public struct HeroBloodLayoutPlain : IHeroBloodLayout
{
    public static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord12().zw, i.texcoord13().xy); }
    public static float4 normalAoUvs(D4Interpolants i) { return float4(i.texcoord14().xy, i.texcoord14().xy); }
    public static float4 detailUvs(D4Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().xy); }
    public static float4 detailUvs2(D4Interpolants i) { return float4(i.texcoord16().xy, i.texcoord15().zw); }
    public static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord17().zw, i.texcoord18().xy); }
    public static float2 iridescenceMaskUv(D4Interpolants i) { return i.texcoord18().zw; }
    public static float2 emissiveMaskUv(float4 uv0) { return uv0.xy; }
    public static float2 bloodNormalUv(float4 uv0, float scroll)
    {
        return float2(mat(Normal5UVSet) * (uv0.z - uv0.x) + uv0.x, (scroll + uv0.y) + mat(Normal5UVSet) * (uv0.w - uv0.y));
    }
};

/// What the blood flow graphs share before their emission: the surface but for it,
/// and the emission's terms.
struct HeroBloodParts
{
    D4ActorSurface surface;
    float3 viewDir;
    float3 highlight;
    /// The emissive maps', the blood's dimming applied.
    float emissive;
    /// The rim glow of the mapped normal, and of the frosted one.
    float glow, glowFinal;
    /// The hit flash's emission, by its proximity.
    float flash;
};

/// The blood layer, iridescence, dyes, detail normals, frost, blood and hit flash.
struct HeroBloodFlowBody<D : IHeroDissolve, L : IHeroBloodLayout>
{
    static HeroBloodParts evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.normalAoUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = i.texcoord11().z;

        // The blood layer: its UV dragged along the flow map by time, then distorted by the noise.
        float2 uvLayer = bloodLayerUv(obj, uv0);
        float flow = d4Sample(tex88, d4MatTexTransform(D4_MATTEX_BLOOD_FLOW, uvLayer)).x * 2.0 - 1.0;
        float2 uvFlow = float2(uvLayer.x, ((mat(UVDistortionBloodSpeed) * 0.00999999978) * d4Time()) * flow + uvLayer.y);
        float2 noise = d4SampleWith(tex105, uvNoiseSampler, d4MatTexTransform(D4_MATTEX_BLOOD_NOISE, uvFlow)).xy;
        float2 uvBlood = uvLayer + (noise * 0.200000003 - 0.100000001) * mat(UVDistortionGlobalStrengthBlood);

        // The blood mask (its edge for the normal's lift), and the layer's amount (x) and
        // the iridescence's (y).
        float maskMap = d4Sample(tex221, uv0.xy).x;
        float edge = saturate(d4Pow(((maskMap * 1.20000005) * mat(AlphaBrightnessGlobal)) / mat(BloodNormalEdgeBlendThickness),
                                    mat(NormalBlendSharpness)));
        float bloodMask = saturate(clamp(maskMap, 0.0, 1.0) * 2.0 - 1.0);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float4 layer = d4Sample(tex107, uvLayer);

        // Normal: the blood's map (weaker toward the silhouette, scrolled on its own UV)
        // over the scaled base map, its z lifted toward the mask's edge; laid over the
        // base where the mask is, then the detail sets'.
        float2 uvBloodNormal = L.bloodNormalUv(uv0, d4Time() * mat(BloodFlowScrollSpeedMain));
        float2 bloodXy = d4Sample(tex51, bloodNormalUv(uvBloodNormal, uvBlood)).xy * 2.0 - 1.0;
        float bloodZ = d4NormalZ(bloodXy);
        float2 baseXy = d4Sample(normal, uvB.xy).xy * 2.0 - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float bloodStrength = (layer.x * (1.0 - d4Pow(1.0 - abs(gDotV), 3.0))) * mat(BloodFlowNormalIntensity);
        float baseStrength = mat(NormalIntensity);
        float3 bloodN = normalize(float3(bloodXy.x * bloodStrength + baseXy.x * baseStrength,
                                         bloodXy.y * bloodStrength + baseXy.y * baseStrength,
                                         (baseZ * baseStrength + 1.0) + (bloodZ - 1.0) * bloodStrength));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 baseN = lerp(float3(baseXy, baseZ), flowN, bloodMask);

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);
        float3 n = sets.laidStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);
        float3 nvUnit = normalize(nv);

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The iridescence: a band of a fresnel on the base normal map leant toward the
        // vertex normal, where its mask is.
        float inverse = d4Switch(mat(IridescentFresnelInverse));
        float power = d4IridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);
        float3 nIrid = (g - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(d4Pow(1.0 - dot(v, normalize(nIrid)), power));
        fresnel = d4InvertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float bandEdge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float bandLo = d4SmoothCurve(saturate(((-1.0 - bandEdge) + fresnel) / width));
        float bandHi = d4SmoothCurve(saturate((((bandEdge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (bandHi - bandLo)) *
                      d4Sample(worldDyeMask, L.iridescenceMaskUv(i)).x;

        // Albedo: the blood's colour over the map by the mask; its hue turned and its
        // saturation capped by the band (type 0), or the ramp at the band over it (type 1).
        float4 albedoMap = d4Sample(albedo, uvA.zw);
        float3 bloodColor = d4Sample(tex15, d4MatTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, bloodMask);
        float3 hsv = d4RgbToHsv(bloodied);
        float3 irid = d4HsvToRgb(float3(frac(hsv.x + shift),
                                        (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y, hsv.z));
        float metalMap = d4Sample(metal, uvA.xy).x;
        float3 hued = lerp(bloodied, irid, ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * layer.y);
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 ramped = lerp(bloodied, d4SampleWith(tex89, rampSampler, float2(rampU, rampU)).xyz, shift);
        float3 iridColor = mat(IridescentColorType) == 1.0 ? ramped : hued;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset; the roughness
        // and metal lean to the blood's where the layer is.
        float bloodAmount = bloodMask * layer.x;
        float roughMap = d4Sample(roughness, uv0.xy).x;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, iridColor,
                          ((bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap)) + roughMap);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float emMask = d4Sample(tex86, L.emissiveMaskUv(uv0)).x;
        float twoSided = mat(FresnelDoubleSided);
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, uvE.zw, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(dye.roughness);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x * d4ActorFresnel(dot(v, nvUnit), twoSided, mat(FresnelPower),
                                                                               mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 base = dye.over(iridColor);
        float3 color = lerp(base, emColor, mat(EmissiveColorLerp) * emMask + emMap);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);

        // Blood, then the override colour by the rim glow of the mapped normal.
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(nvUnit, height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        color = hit.over(color);

        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalSrc = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : metalBlood;
        float metalness = metalSrc - metalSrc * blood;
        float wet = d4ActorWetness();
        color = color * d4WetDarken(metalness, wet);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = d4Sample(ao, uvB.zw).x;
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 highlight = d4ActorHighlight(gDotV);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        // The override again, by the rim glow of the frosted normal.
        float glowFinal = d4ActorRimGlow(normalize(nvFrosted), height);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);

        HeroBloodParts parts;
        parts.surface.albedo = lerp(lit, over.xyz, over.w * glowFinal);
        parts.surface.roughness = d4FrostedRoughness(roughWet, frost);
        parts.surface.metal = d4FrostedMetal(metalness, frost);
        parts.surface.ao = mat(AOMultiplier) * ao;
        parts.surface.viewNormal = nvFrosted;
        parts.surface.emission = 0.0;
        parts.surface.visible = d4FadeKept(i);
        parts.surface.alpha = D.alpha(albedoMap.w, d4BoundsAngle(obj), i);
        parts.viewDir = vd;
        parts.highlight = highlight;
        parts.emissive = ((mat(EmissiveTextureMultiplier) * (emMask + emMap)) * mat(EmissiveMultiplier)) *
                         d4BloodEmissionScale(blood);
        parts.glow = glow;
        parts.glowFinal = glowFinal;
        parts.flash = hit.emission();
        return parts;
    }
};

public struct HeroBloodFlow<D : IHeroDissolve> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        HeroBloodParts parts = HeroBloodFlowBody<D, HeroBloodLayoutPlain>.evaluate(i);
        D4ActorSurface s = parts.surface;
        s.emission = mad(d4LumaRec709(parts.highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (parts.emissive + parts.glow) + parts.flash) / d4Exposure(tex151, exposureSampler) +
                     parts.glowFinal;
        return s;
    }
};
