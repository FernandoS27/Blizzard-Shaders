// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing blood (`hero_opaque_bloodFlow` and its alpha test): a blood
// layer dragged along a flow map and distorted, its colour and normal over the base
// where the blood mask is; an iridescence turning the albedo's hue, or a gradient
// ramp over it; and the hero's dyes, detail normals, frost, blood and hit flash.

implementing d4_shaders;
using namespace diablo4;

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
    if (type == LayerUv.First)
        return uv0.xy;
    if (type == LayerUv.Second)
        return uv0.zw;
    if (type == LayerUv.BoundsCylinder)
        return actor::boundsCylinderUv(obj);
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
    static float4 baseUvs(Interpolants i);
    static float4 normalAoUvs(Interpolants i);
    /// The detail sets 1 (xy) and 2 (zw); 3 (xy) and the dye mask (zw).
    static float4 detailUvs(Interpolants i);
    static float4 detailUvs2(Interpolants i);
    /// The emissive map (xy) and its colour map (zw).
    static float4 emissiveUvs(Interpolants i);
    static float2 iridescenceMaskUv(Interpolants i);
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
    public static float4 baseUvs(Interpolants i) { return float4(i.texcoord12().zw, i.texcoord13().xy); }
    public static float4 normalAoUvs(Interpolants i) { return float4(i.texcoord14().xy, i.texcoord14().xy); }
    public static float4 detailUvs(Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().xy); }
    public static float4 detailUvs2(Interpolants i) { return float4(i.texcoord16().xy, i.texcoord15().zw); }
    public static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord17().zw, i.texcoord18().xy); }
    public static float2 iridescenceMaskUv(Interpolants i) { return i.texcoord18().zw; }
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
    actor::Surface surface;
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
    static HeroBloodParts evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.normalAoUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = i.texcoord11().z;

        // The blood layer: its UV dragged along the flow map by time, then distorted by the noise.
        float2 uvLayer = bloodLayerUv(objectPos, uv0);
        float flow = sampleMap(tex88, matTexTransform(D4_MATTEX_BLOOD_FLOW, uvLayer)).x * 2.0 - 1.0;
        float2 uvFlow = float2(uvLayer.x, ((mat(UVDistortionBloodSpeed) * 0.00999999978) * scene::time()) * flow + uvLayer.y);
        float2 noise = sampleMapWith(tex105, uvNoiseSampler, matTexTransform(D4_MATTEX_BLOOD_NOISE, uvFlow)).xy;
        float2 uvBlood = uvLayer + (noise * 0.200000003 - 0.100000001) * mat(UVDistortionGlobalStrengthBlood);

        // The blood mask (its edge for the normal's lift), and the layer's amount (x) and
        // the iridescence's (y).
        float maskMap = sampleMap(tex221, uv0.xy).x;
        float edge = saturate(powExp2(((maskMap * 1.20000005) * mat(AlphaBrightnessGlobal)) / mat(BloodNormalEdgeBlendThickness),
                                    mat(NormalBlendSharpness)));
        float bloodMask = saturate(clamp(maskMap, 0.0, 1.0) * 2.0 - 1.0);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float4 layer = sampleMap(tex107, uvLayer);

        // Normal: the blood's map (weaker toward the silhouette, scrolled on its own UV)
        // over the scaled base map, its z lifted toward the mask's edge; laid over the
        // base where the mask is, then the detail sets'.
        float2 uvBloodNormal = L.bloodNormalUv(uv0, scene::time() * mat(BloodFlowScrollSpeedMain));
        float2 bloodXy = sampleMap(tex51, bloodNormalUv(uvBloodNormal, uvBlood)).xy * 2.0 - 1.0;
        float bloodZ = normalZ(bloodXy);
        float2 baseXy = sampleMap(normal, uvB.xy).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float bloodStrength = (layer.x * (1.0 - powExp2(1.0 - abs(gDotV), 3.0))) * mat(BloodFlowNormalIntensity);
        float baseStrength = mat(NormalIntensity);
        float3 bloodN = normalize(float3(bloodXy.x * bloodStrength + baseXy.x * baseStrength,
                                         bloodXy.y * bloodStrength + baseXy.y * baseStrength,
                                         (baseZ * baseStrength + 1.0) + (bloodZ - 1.0) * bloodStrength));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 baseN = lerp(float3(baseXy, baseZ), flowN, bloodMask);

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);
        float3 n = sets.laidStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);
        float3 unitViewNormal = normalize(viewNormal);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The iridescence: a band of a fresnel on the base normal map leant toward the
        // vertex normal, where its mask is.
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        float power = actor::iridescentPower(mat(IridescentFresnelPower), inverse);
        float3 nvBase = mul(float3(baseXy, baseZ), tbn);
        float3 nIrid = (geomNormal - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(powExp2(1.0 - dot(viewVec, normalize(nIrid)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float bandEdge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float bandLo = smoothCurve(saturate(((-1.0 - bandEdge) + fresnel) / width));
        float bandHi = smoothCurve(saturate((((bandEdge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (bandHi - bandLo)) *
                      sampleMap(worldDyeMask, L.iridescenceMaskUv(i)).x;

        // Albedo: the blood's colour over the map by the mask; its hue turned and its
        // saturation capped by the band (type 0), or the ramp at the band over it (type 1).
        float4 albedoMap = sampleMap(albedo, uvA.zw);
        float3 bloodColor = sampleMap(tex15, matTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, bloodMask);
        float3 hsv = rgbToHsv(bloodied);
        float3 irid = hsvToRgb(float3(frac(hsv.x + shift),
                                        (min(max(hsv.y, 0.0), mat(IridescentMaximumSaturation)) - hsv.y) * shift + hsv.y, hsv.z));
        float metalMap = sampleMap(metal, uvA.xy).x;
        float3 hued = lerp(bloodied, irid, ((metalMap - 1.0) * mat(IridescentMetalFactor) + 1.0) * layer.y);
        float rampU = mat(IridescentColorGradientBoost) * shift;
        float3 ramped = lerp(bloodied, sampleMapWith(tex89, rampSampler, float2(rampU, rampU)).xyz, shift);
        float3 iridColor = mat(IridescentColorType) == IridescentColor.Ramp ? ramped : hued;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset; the roughness
        // and metal lean to the blood's where the layer is.
        float bloodAmount = bloodMask * layer.x;
        float roughMap = sampleMap(roughness, uv0.xy).x;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, iridColor,
                          ((bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap)) + roughMap);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float emMask = sampleMap(tex86, L.emissiveMaskUv(uv0)).x;
        float twoSided = mat(FresnelDoubleSided);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);

        float roughDetail = sets.roughness(dye.roughness);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x * actor::fresnel(dot(viewVec, unitViewNormal), twoSided, mat(FresnelPower),
                                                                               mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 base = dye.over(iridColor);
        float3 color = lerp(base, emColor, mat(EmissiveColorLerp) * emMask + emMap);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);

        // Blood, then the override colour by the rim glow of the mapped normal.
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(unitViewNormal, height);
        float4 over = actor::overrideColor();
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        color = hit.over(color);

        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalSrc = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : metalBlood;
        float metalness = metalSrc - metalSrc * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = color * wet.darkening(metalness);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = sampleMap(ao, uvB.zw).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrosted = frost.normal(n, objectPos);
        float3 nvFrosted = mul(nFrosted, tbn);
        float3 highlight = actor::highlight(gDotV);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        // The override again, by the rim glow of the frosted normal.
        float glowFinal = actor::rimGlow(normalize(nvFrosted), height);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        HeroBloodParts parts;
        parts.surface.albedo = lerp(lit, over.xyz, over.w * glowFinal);
        parts.surface.roughness = frost.roughness(roughWet);
        parts.surface.metal = frost.metal(metalness);
        parts.surface.ao = mat(AOMultiplier) * ao;
        parts.surface.viewNormal = nvFrosted;
        parts.surface.emission = 0.0;
        parts.surface.visible = fadeKept(i);
        parts.surface.alpha = D.alpha(albedoMap.w, actor::boundsAngle(objectPos), i);
        parts.viewDir = viewDir;
        parts.highlight = highlight;
        parts.emissive = ((mat(EmissiveTextureMultiplier) * (emMask + emMap)) * mat(EmissiveMultiplier)) *
                         blood.emissionScale();
        parts.glow = glow;
        parts.glowFinal = glowFinal;
        parts.flash = hit.emission();
        return parts;
    }
};

public struct HeroBloodFlow<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroBloodParts parts = HeroBloodFlowBody<D, HeroBloodLayoutPlain>.evaluate(i);
        actor::Surface s = parts.surface;
        s.emission = mad(lumaRec709(parts.highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (parts.emissive + parts.glow) + parts.flash) / readExposure(tex151, exposureSampler) +
                     parts.glowFinal;
        return s;
    }
};
