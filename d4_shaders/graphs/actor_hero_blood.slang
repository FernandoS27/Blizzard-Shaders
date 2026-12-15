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
    float4 r0 = gMatTex[D4_MATTEX_BLOOD_NORMAL], r1 = gMatTex[D4_MATTEX_BLOOD_NORMAL + 1];
    return float2((r0.w + layerUv.x) + mad(r0.y, uv.y, r0.x * uv.x), (r1.w + layerUv.y) + mad(r1.y, uv.y, r1.x * uv.x));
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
        float4 t = i.viewTangent();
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
        float edge = saturate(exp2(log2(((maskMap * 1.20000005) * mat(AlphaBrightnessGlobal)) / mat(BloodNormalEdgeBlendThickness)) *
                                   mat(NormalBlendSharpness)));
        float m = saturate(clamp(maskMap, 0.0, 1.0) * 2.0 - 1.0);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float4 layer = d4Sample(tex107, uvLayer);

        // Normal: the blood's map (weaker toward the silhouette, scrolled on its own UV)
        // over the scaled base map, its z lifted toward the mask's edge; laid over the
        // base where the mask is, then the detail sets'.
        float2 uvN = L.bloodNormalUv(uv0, d4Time() * mat(BloodFlowScrollSpeedMain));
        float2 bn = d4Sample(tex51, bloodNormalUv(uvN, uvBlood)).xy * 2.0 - 1.0;
        float bz = sqrt(max(1.0 - bn.x * bn.x - bn.y * bn.y, 0.0));
        float2 nb = d4Sample(normal, uvB.xy).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float k = (layer.x * (1.0 - exp2(log2(1.0 - abs(gDotV)) * 3.0))) * mat(BloodFlowNormalIntensity);
        float ni = mat(NormalIntensity);
        float3 bloodN = normalize(float3(bn.x * k + nb.x * ni, bn.y * k + nb.y * ni, (zb * ni + 1.0) + (bz - 1.0) * k));
        float3 flowN = normalize(normalize(float3(bloodN.xy, bloodN.z * (edge * 2.0 + 1.0))) * length(bloodN));
        float3 nbase = lerp(float3(nb, zb), flowN, m);

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nbase.x * z1 + k1 * n1.x * nbase.z, nbase.y * z1 + k1 * n1.y * nbase.z, nbase.z * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((a.x * z2) * ra + k2 * n2.x * za, (a.y * z2) * ra + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((b.x * z3) * rb + k3 * n3.x * zb2, (b.y * z3) * rb + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);
        float3 nvn = normalize(nv);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The iridescence: a band of a fresnel on the base normal map leant toward the
        // vertex normal, where its mask is.
        float inverse = saturate(ceil(mat(IridescentFresnelInverse)));
        float power = (0.330000013 / mat(IridescentFresnelPower) - mat(IridescentFresnelPower)) * inverse +
                      mat(IridescentFresnelPower);
        float3 nvBase = mul(float3(nb, zb), tbn);
        float3 nIrid = (g - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = saturate(exp2(log2(1.0 - dot(v, normalize(nIrid))) * power));
        fresnel = (fresnel * -2.0 + 1.0) * inverse + fresnel;
        float cut = 1.0 - mat(IridescenceCutoff);
        float bandEdge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float bandLo = heroSmooth01(saturate(((-1.0 - bandEdge) + fresnel) / width));
        float bandHi = heroSmooth01(saturate((((bandEdge - 1.0) + width) + fresnel) / width));
        float shift = ((mat(IridescenceIntensity) * mat(IridescentFresnelSlope)) * (bandHi - bandLo)) *
                      d4Sample(worldDyeMask, L.iridescenceMaskUv(i)).x;

        // Albedo: the blood's colour over the map by the mask; its hue turned and its
        // saturation capped by the band (type 0), or the ramp at the band over it (type 1).
        float4 albedoMap = d4Sample(albedo, uvA.zw);
        float3 bloodColor = d4Sample(tex15, d4MatTexTransform(D4_MATTEX_BLOOD_COLOR, uvBlood)).xyz;
        float3 bloodied = lerp(albedoMap.xyz, bloodColor, m);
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
        float bloodAmount = m * layer.x;
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float roughMap = d4Sample(roughness, uv0.xy).x;
        float rough = ((bloodAmount * mat(BloodRoughnessBlend)) * (mat(BloodRoughness) - roughMap)) + roughMap;
        float3 dyed = iridColor;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvD.zw).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                           : (uint(d4Sample(tex54, uvD.zw).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }

        // Emission: the mask, the fresnel-weighted map and the colour.
        float emMask = d4Sample(tex86, L.emissiveMaskUv(uv0)).x;
        float twoSided = mat(FresnelDoubleSided);
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvE.xy).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uvE.zw;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float roughDetail = saturate((((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     dyedRough);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x * d4ActorFresnel(dot(v, nvn), twoSided, mat(FresnelPower),
                                                                               mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 base = lerp(iridColor, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 color = lerp(base, emColor, mat(EmissiveColorLerp) * emMask + emMap);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);

        // Blood, then the override colour by the rim glow of the mapped normal.
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(nvn, height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;

        float metalBlood = ((bloodAmount * mat(BloodMetalnessBlend)) * (mat(BloodMetalness) - metalMap)) + metalMap;
        float metalSrc = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : metalBlood;
        float metalness = metalSrc - metalSrc * blood;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = d4Sample(ao, uvB.zw).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        float3 nvf = mul(nf, tbn);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float3 lit = mad(0.25, highlight, lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost));
        // The override again, by the rim glow of the frosted normal.
        float glowFinal = d4ActorRimGlow(normalize(nvf), height);
        float roughWet = (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0) * lerp(roughDetail, 0.100000001, blood);
        float metalSat = saturate(metalness * 1.20000005);

        HeroBloodParts r;
        r.surface.albedo = lerp(lit, over.xyz, over.w * glowFinal);
        r.surface.roughness = lerp(roughWet, 0.800000012, frost);
        r.surface.metal = metalSat - metalSat * frost;
        r.surface.ao = mat(AOMultiplier) * ao;
        r.surface.viewNormal = nvf;
        r.surface.emission = 0.0;
        r.surface.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        r.surface.alpha = D.alpha(albedoMap.w, d4BoundsAngle(obj), i);
        r.viewDir = vd;
        r.highlight = highlight;
        r.emissive = ((mat(EmissiveTextureMultiplier) * (emMask + emMap)) * mat(EmissiveMultiplier)) *
                     (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017);
        r.glow = glow;
        r.glowFinal = glowFinal;
        r.flash = proximity * flashBoosted;
        return r;
    }
};

public struct HeroBloodFlow<D : IHeroDissolve> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        HeroBloodParts r = HeroBloodFlowBody<D, HeroBloodLayoutPlain>.evaluate(i);
        D4ActorSurface s = r.surface;
        s.emission = mad(d4LumaRec709(r.highlight), mat(ChrHighlightFresnelEmissiveMul), (r.emissive + r.glow) + r.flash) /
                         d4Exposure(tex151, exposureSampler) +
                     r.glowFinal;
        return s;
    }
};
