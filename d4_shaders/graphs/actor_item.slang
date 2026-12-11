// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' standard surface (`item_opaque` and its alpha-test, dithered and
// vertex-animation variants).

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Where an item variant's maps sit among its interpolants.
public struct ItemUvs
{
    public float2 metal, albedo, ao, normal;
    public float2 detail1, detail2, detail3, mask;
    public float2 opacity, emissive, emissiveColor;
};

/// Metal and albedo, AO and normal, the detail sets (the dye mask last), then the opacity
/// mask, the emissive fresnel map and the emissive colour map.
ItemUvs itemUvs(float4 base, float4 aoNormal, float4 details, float4 details2, float2 opacity, float2 emissive,
                float2 emissiveColor)
{
    ItemUvs u;
    u.metal = base.xy;
    u.albedo = base.zw;
    u.ao = aoNormal.xy;
    u.normal = aoNormal.zw;
    u.detail1 = details.xy;
    u.detail2 = details.zw;
    u.detail3 = details2.xy;
    u.mask = details2.zw;
    u.opacity = opacity;
    u.emissive = emissive;
    u.emissiveColor = emissiveColor;
    return u;
}

public interface IItemLayout
{
    static ItemUvs uvs(D4Interpolants i);
}

public struct ItemLayoutStandard : IItemLayout
{
    public static ItemUvs uvs(D4Interpolants i)
    {
        return itemUvs(i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord13(), i.texcoord14().xy,
                       i.texcoord14().zw, i.texcoord15().xy);
    }
};

/// `_vertanim_pulse`: no opacity mask, so the emissive maps move up.
public struct ItemLayoutPulse : IItemLayout
{
    public static ItemUvs uvs(D4Interpolants i)
    {
        return itemUvs(i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord13(), float2(0.0, 0.0),
                       i.texcoord14().xy, i.texcoord14().zw);
    }
};

/// `_vertexanim_noise_directional`: the vertex noise takes TEXCOORD12's and 13's xy.
public struct ItemLayoutNoise : IItemLayout
{
    public static ItemUvs uvs(D4Interpolants i)
    {
        return itemUvs(i.texcoord10(), i.texcoord11(), float4(i.texcoord12().zw, i.texcoord13().zw), i.texcoord14(),
                       float2(0.0, 0.0), i.texcoord15().xy, i.texcoord15().zw);
    }
};

/// `_pivotmovement`: the pivot takes TEXCOORD10, and there is no opacity mask.
public struct ItemLayoutPivot : IItemLayout
{
    public static ItemUvs uvs(D4Interpolants i)
    {
        return itemUvs(i.texcoord11(), i.texcoord12(), i.texcoord13(), i.texcoord14(), float2(0.0, 0.0),
                       i.texcoord15().xy, i.texcoord15().zw);
    }
};

/// `_pbr_vertanim_vrig_*`: the rig takes TEXCOORD10.
public struct ItemLayoutVrig : IItemLayout
{
    public static ItemUvs uvs(D4Interpolants i)
    {
        return itemUvs(i.texcoord11(), i.texcoord12(), i.texcoord13(), i.texcoord14(), i.texcoord15().xy,
                       i.texcoord15().zw, i.texcoord16().xy);
    }
};

/// `_cloth`: as the standard, the opacity mask on the first UV set.
public struct ItemLayoutCloth : IItemLayout
{
    public static ItemUvs uvs(D4Interpolants i)
    {
        return itemUvs(i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord13(), i.texcoord8().xy,
                       i.texcoord14().xy, i.texcoord14().zw);
    }
};

/// `_subsurface`: the subsurface mask takes TEXCOORD11's xy and the translucency map
/// TEXCOORD15's, so each map after moves up.
public struct ItemLayoutSubsurface : IItemLayout
{
    public static ItemUvs uvs(D4Interpolants i)
    {
        return itemUvs(i.texcoord10(), float4(i.texcoord11().zw, i.texcoord12().xy),
                       float4(i.texcoord12().zw, i.texcoord13().xy), float4(i.texcoord13().zw, i.texcoord14().xy),
                       i.texcoord14().zw, i.texcoord15().zw, i.texcoord16().xy);
    }
};

/// `_subsurface`: the translucency map, kept above a floor, tints the hero
/// translucency colour where the subsurface mask is set.
public struct ItemTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, i.texcoord15().xy).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord11().xy).x > 0.5; }
};

/// What an item's alpha test compares.
public interface IItemOpacity
{
    static float alpha(float albedoAlpha, ItemUvs uv, D4Interpolants i);
}

public struct ItemOpacityAlbedo : IItemOpacity
{
    public static float alpha(float albedoAlpha, ItemUvs uv, D4Interpolants i) { return albedoAlpha; }
};

/// The opacity mask times the albedo's alpha.
public struct ItemOpacityMask : IItemOpacity
{
    public static float alpha(float albedoAlpha, ItemUvs uv, D4Interpolants i)
    {
        return d4Sample(tex87, uv.opacity).x * albedoAlpha;
    }
};

/// `_dithered`: the masked alpha against the frame's blue noise, scaled and offset.
public struct ItemOpacityDithered : IItemOpacity
{
    public static float alpha(float albedoAlpha, ItemUvs uv, D4Interpolants i)
    {
        float noise = blueNoise.SampleLevel(d4Sampler1, i.position().xy * 0.015625, 0.0).x;
        float threshold = mat(NoiseOffset) + frac(d4FrameCount() * 1.61802995 + noise) * mat(NoiseScale);
        return d4Sample(tex87, uv.opacity).x * albedoAlpha > threshold ? 1.0 : 0.0;
    }
};

/// The item's shading: its last touch to the albedo, and the hostile glow added to its
/// emission (each program has its own order).
public interface IItemShading
{
    static float3 albedo(float3 lit, float3 viewDir, float3 normal, float metal, D4Interpolants i);
    static float emission(float emission, float rim2);
}

public struct ItemShadingStandard : IItemShading
{
    public static float3 albedo(float3 lit, float3 viewDir, float3 normal, float metal, D4Interpolants i) { return lit; }
    public static float emission(float emission, float rim2) { return mat(PvPGlowIntensity) * rim2 * d4PvpTint() + emission; }
};

/// `_cloth`: a fuzzy sheen toward the silhouette, brighter on bright albedo, where the
/// cloth mask and the metal leave it.
public struct ItemShadingCloth : IItemShading
{
    public static float3 albedo(float3 lit, float3 viewDir, float3 normal, float metal, D4Interpolants i)
    {
        float3 fuzzy = d4ClothFuzz(lit, viewDir, normal, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        return lerp(fuzzy, lit, saturate((1.0 - d4Sample(tex108, i.texcoord8().xy).x) + metal));
    }
    public static float emission(float emission, float rim2) { return (d4PvpTint() * rim2) * mat(PvPGlowIntensity) + emission; }
};

/// The hero surface without dyes, frost or the character fresnel: detail normals by
/// the dye mask's channel, blood, wetness, the hit flash and the highlight, and the
/// red tint and glow of a hostile player's item.
public struct ItemOpaque<L : IItemLayout, O : IItemOpacity, S : IItemShading> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        ItemUvs uv = L.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uv.mask).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it (the hero's,
        // but for the third set's order).
        float2 n1 = d4Sample(tex212, uv.detail1).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uv.detail2).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uv.detail3).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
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
        float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = d4Sample(tex86, uvEm).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float mask = mat(UseSharpen) > 0.5 ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + emMask) / (sharpen * 2.0))
                                           : emMask;
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float highlightFresnel = exp2(log2(1.0 - gDotV) * hf.y);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float3 nfin = normalize(nv);
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float4 over = d4ActorOverrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float emission = ((((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                               (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                           glow) +
                          proximity * flashBoosted +
                          d4LumaRec709(d4HighlightColor()) * highlightFresnel) /
                         d4Exposure(tex151, exposureSampler);
        float3 lit = ((((tinted - color) + (flashColor - tinted) * flashMix) * proximity) + color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        float roughDetail = saturate((((d4Sample(tex218, uv.detail1).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uv.detail2).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uv.detail3).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     d4Sample(roughness, uv0.xy).x);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));

        D4ActorSurface s;
        s.metal = saturate(metalness * 1.20000005);
        s.albedo = S.albedo(lerp(lit, float3(0.5, 0.00999999978, 0.00999999978), pvp), vd, nfin, s.metal, i);
        s.roughness = lerp(roughDetail, 0.100000001, blood) * (wet * (metalness * 0.180000007 - 0.600000024) + 1.0);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = S.emission(emission, rim2);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
