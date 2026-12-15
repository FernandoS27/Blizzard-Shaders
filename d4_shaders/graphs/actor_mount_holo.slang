// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_pbr_holographic_ditherBlur`: the mount's surface under a holographic
// sheen. A fresnel of the base normal, leant toward the vertex normal and biased,
// reads a colour ramp by a noise, lays it over the albedo and scales its saturation,
// and lights the emissive mask.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO on 12, albedo and the gradient noise on 13, the normal and the first
/// detail set on 14, the other two on 15, the dye mask and the emissive map on 16 and
/// the emissive colour map on 17's xy.
public struct MountHoloLayout : IHeroVariant
{
    public static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord12().xy, i.texcoord13().xy); }
    public static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord12().zw, i.texcoord14().xy); }
    public static float2 emissiveMaskUv(float4 uv0, D4Interpolants i) { return mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy; }
    public static float frostMask(D4Interpolants i) { return i.texcoord11().z; }
    public static float4 detailUvs(D4Interpolants i) { return float4(i.texcoord14().zw, i.texcoord15().xy); }
    public static float4 detailUvs2(D4Interpolants i) { return float4(i.texcoord15().zw, i.texcoord16().xy); }
    public static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord16().zw, i.texcoord17().xy); }
    public static float packedMetal(float4 dyeTex) { return dyeTex.z; }
    public static float3 dye(float3 albedo, float3 dyed, float4 dyeTex)
    {
        return lerp(albedo, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
    }
};

/// The view against the base normal (in view space) leant toward the vertex normal.
public float d4HoloFacing(float3 v, float3 baseNormal, float3 g)
{
    float3 h = (g - baseNormal) * mat(FresnelVertexNormalInfluence) + baseNormal;
    return dot(v, normalize(h));
}

/// The holographic fresnel of @p facing: to a power, biased, by the strength.
public float d4HoloFresnel(float facing)
{
    return (exp2(log2(1.0 - facing) * mat(FresnelPower)) * (1.0 - mat(FresnelBias)) + mat(FresnelBias)) * mat(FresnelStrength);
}

public struct MountHolographic<O : IMountOpacity, L : IHeroVariant> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it.
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((ra * z2) * a.x + k2 * n2.x * za, (ra * z2) * a.y + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((b.x * z3) * rb + k3 * n3.x * zb2, (b.y * z3) * rb + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The sheen: the ramp by the fresnel and the noise, over the albedo, its saturation scaled.
        float holo = d4HoloFresnel(d4HoloFacing(v, mul(float3(nb, zb), tbn), g));
        float shift = mat(GradientShiftStrength) * (holo + d4Sample(tex99, i.texcoord13().zw).x * mat(GradientNoiseStrength));
        float sheen = saturate(holo);
        float3 sheened = lerp(d4Sample(albedo, uvA.zw).xyz, d4Sample(tex89, float2(shift, shift)).xyz, sheen);
        float3 hsv = d4RgbToHsv(sheened);
        float3 albedoMap = d4HsvToRgb(float3(hsv.x, saturate(lerp(hsv.y, hsv.y * mat(ColorSaturationMultiplier), sheen)), hsv.z));

        // The dye: as the hero's.
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dyeTex) : d4Sample(metal, uvA.xy).x;
        float3 dyed = albedoMap;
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

        // Emission: the mask lit by the sheen, the fresnel-weighted map and the colour.
        float mask = mat(HolographicEmissiveMultiplier) * holo +
                     d4Sample(tex86, L.emissiveMaskUv(uv0, i)).x * mat(HolographicEmissiveTextureMultiplier);
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvE.xy).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uvE.zw;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 base = L.dye(albedoMap, dyed, dyeTex);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        color = color * wetDarken;

        // Frost: as the hero's, an ice tint and normal.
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
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float roughDetail = saturate(((((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2) +
                                       dyedRough) +
                                      ((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1)) +
                                     ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3));
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughDetail * (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0), 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(d4Sample(albedo, uvA.zw).w, i);
        return s;
    }
};

/// `mount_hair_holographic`: the mount hair's maps but the emissive mask on 13's zw and
/// its colour map on 13's xy, the roughness on 14's xy; the NPCs' emissive tint.
public struct MountHairHolo : INpcHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 aoUv(D4Interpolants i) { return i.texcoord11().xy; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float roughnessMap(D4Interpolants i) { return d4Sample(roughness, i.texcoord14().xy).x; }
    public static float coverage(float albedoAlpha, D4Interpolants i) { return albedoAlpha * i.color0().x; }
    public static float edge(float facing) { return saturate(facing * 10.0); }
    public static float3 strand(float2 w, float3 n, float4 t, float3 bitangent, D4Interpolants i)
    {
        return w.x * t.xyz + bitangent * w.y;
    }
    public static float2 strandWeights(D4Interpolants i)
    {
        float noise = hairNoise(noiseUv(i));
        return float2(noise + 0.219520003, noise + 1.0);
    }
    public static float3 emissiveTint(float3 color, float emMask, D4Interpolants i)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv(i));
    }
    public static float emissive(float emMask) { return npcHairEmissive(emMask); }
    public static float reflectance() { return hairReflectance(); }
};

/// The mount hair under the holographic sheen: the ramp laid over the strands' colour by
/// a noise and the fresnel (taken two-sided), its saturation scaled; the fresnel lights
/// the emissive mask.
public struct MountHairHolographic<L : INpcHairLayout> : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 nbRaw = d4Sample(normal, L.normalUv(i)).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float holo = d4HoloFresnel(abs(d4HoloFacing(v, nv, g)));
        float sheen = saturate(holo);

        float ao = d4Sample(ao, L.aoUv(i)).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           heroSmooth01(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), heroSmooth01(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = d4Sample(albedo, uv0);
        float3 base = albedoMap.xyz * hair;
        float shift = mat(GradientShiftStrength) * holo;
        float3 sheened = ((d4Sample(tex89, float2(shift, shift)).xyz - base) * d4Sample(tex99, i.texcoord12().zw).x) * sheen + base;
        float3 hsv = d4RgbToHsv(sheened);
        float emMask = saturate(d4Sample(tex86, L.emissiveMaskUv(i)).x + mat(HolographicEmissiveMultiplier) * holo);
        float3 color = L.emissiveTint(d4HsvToRgb(float3(hsv.x, saturate(lerp(hsv.y, hsv.y * mat(ColorSaturationMultiplier), sheen)),
                                                        hsv.z)),
                                      emMask, i);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        // Held off by row 59's x, where the NPCs' surface reads its y.
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        h.surface.roughness = lerp(hairRoughness(L.roughnessMap(i)) * (1.0 - wet * 0.600000024), 0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), L.emissive(emMask) + glow) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(L.coverage(albedoMap.w, i) * L.edge(abs(dot(vd, g))), i.position().xy);
        h.strand = L.strand(L.strandWeights(i), normalize(h.surface.viewNormal), t, bitangent, i);
        h.shading = hairShading(L.reflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
