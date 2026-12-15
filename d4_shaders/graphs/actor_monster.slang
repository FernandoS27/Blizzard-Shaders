// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' skin (`monster_opaque_skin` and its alpha-test, double-sided,
// dissolve and layered-dissolve variants): one normal map, a subsurface mask and
// the death darkening.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Where a monster variant's maps sit among its interpolants.
public struct MonsterUvs
{
    public float2 metal, subsurface, albedo, ao, normal, translucency, emissive, emissiveColor;
    /// The dissolve's noise (the layered one's mask) and swipe maps.
    public float2 dissolveNoise, dissolveSwipe;
};

public interface IMonsterLayout
{
    static MonsterUvs uvs(D4Interpolants i);
}

/// Metal and the subsurface mask in TEXCOORD12, albedo and AO in 13, the normal and
/// the translucency in 14, the emissive maps in 15.
public struct MonsterLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord12().xy;
        u.subsurface = i.texcoord12().zw;
        u.albedo = i.texcoord13().xy;
        u.ao = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord14().zw;
        u.emissive = i.texcoord15().xy;
        u.emissiveColor = i.texcoord15().zw;
        // The dissolve wraps around the bounds.
        float4 obj = i.texcoord7();
        u.dissolveNoise = float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// `_dissolve_UVSet1`: the dissolve's maps on UV sets of their own, the swipe's in
/// TEXCOORD12's zw, so each map after moves up.
public struct MonsterLayoutSkinUvDissolve : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord12().xy;
        u.dissolveSwipe = i.texcoord12().zw;
        u.subsurface = i.texcoord13().xy;
        u.albedo = i.texcoord13().zw;
        u.ao = i.texcoord14().xy;
        u.normal = i.texcoord14().zw;
        u.translucency = i.texcoord15().xy;
        u.emissive = i.texcoord15().zw;
        u.emissiveColor = i.texcoord16().xy;
        u.dissolveNoise = i.texcoord16().zw;
        return u;
    }
};

/// `_layeredDissolve`: metal in TEXCOORD12's zw, albedo and the dissolve's mask in 13,
/// the subsurface mask and AO in 14, the normal and the translucency in 15, the emissive
/// maps in 16; the dissolve map on a UV set of the material's choice.
public struct MonsterLayoutSkinLayered : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u;
        u.metal = i.texcoord12().zw;
        u.albedo = i.texcoord13().xy;
        u.dissolveNoise = i.texcoord13().zw;
        u.subsurface = i.texcoord14().xy;
        u.ao = i.texcoord14().zw;
        u.normal = i.texcoord15().xy;
        u.translucency = i.texcoord15().zw;
        u.emissive = i.texcoord16().xy;
        u.emissiveColor = i.texcoord16().zw;
        float4 obj = i.texcoord7();
        float method = mat(DissolveUVMethod);
        u.dissolveSwipe = method == 0.0 ? i.texcoord17().xy
                        : method == 2.0 ? i.texcoord12().xy
                                        : float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
        return u;
    }
};

/// The skin's translucency: the translucency map, kept above a floor, tints the hero
/// translucency colour where the subsurface mask is set.
public struct MonsterTranslucency<L : IMonsterLayout> : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, L.uvs(i).translucency).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, L.uvs(i).subsurface).x > 0.5; }
};

/// What a monster's alpha test compares, and what its dissolve lays over the bloodied
/// colour and adds to the emission.
public interface IMonsterOpacity
{
    static float alpha(float albedoAlpha, MonsterUvs uv, D4Interpolants i);
    static float3 color(float3 bloodied, MonsterUvs uv);
    static float emission(float emission, MonsterUvs uv);
}

public struct MonsterOpacityAlbedo : IMonsterOpacity
{
    public static float alpha(float albedoAlpha, MonsterUvs uv, D4Interpolants i) { return albedoAlpha; }
    public static float3 color(float3 bloodied, MonsterUvs uv) { return bloodied; }
    public static float emission(float emission, MonsterUvs uv) { return emission; }
};

/// `_dissolve`: the albedo's alpha eaten by a noise as the dissolve runs, and cut by a
/// swipe map.
public struct MonsterOpacityDissolve : IMonsterOpacity
{
    public static float alpha(float albedoAlpha, MonsterUvs uv, D4Interpolants i)
    {
        float noise = d4SampleWith(tex46, dissolveNoiseSampler, uv.dissolveNoise).x;
        float eaten = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(noise));
        float swipe = d4SampleWith(tex94, dissolveSampler, uv.dissolveSwipe).x;
        return saturate((eaten * albedoAlpha) * saturate(swipe + mat(CharacterDissolveSwipe)));
    }
    public static float3 color(float3 bloodied, MonsterUvs uv) { return bloodied; }
    public static float emission(float emission, MonsterUvs uv) { return emission; }
};

/// `_layeredDissolve`: the dissolve map, masked, eats the skin through three bands of
/// colour, the first two glowing.
public struct MonsterOpacityLayered : IMonsterOpacity
{
    static float dissolve(MonsterUvs uv)
    {
        return saturate((mat(AlphaDissolve) * 2.0 - 1.0) +
                        d4Sample(tex94, uv.dissolveSwipe).x * d4Sample(tex97, uv.dissolveNoise).x);
    }
    static float inner(MonsterUvs uv) { return dissolve(uv) + (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness)); }

    public static float alpha(float albedoAlpha, MonsterUvs uv, D4Interpolants i)
    {
        return saturate(ceil(dissolve(uv))) * albedoAlpha;
    }
    public static float3 color(float3 bloodied, MonsterUvs uv)
    {
        float first = saturate(ceil(dissolve(uv) + mat(DissolveLayer1Thickness)));
        float second = saturate(ceil(inner(uv)));
        float skin = saturate(ceil(inner(uv) + mat(DissolveLayer3Thickness)));
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first),
                           mat(DissolveLayer3Color).xyz, second);
        return lerp(band, bloodied, skin);
    }
    public static float emission(float emission, MonsterUvs uv)
    {
        return emission + mat(DissolveEmissiveIntensity) * (1.0 - saturate(ceil(inner(uv))));
    }
};

/// Where the skin's variants part: the vertex mask, the emissive mask, what the frost
/// spares and the roughness map's UV.
public interface IMonsterSkinVariant
{
    static float vertexMask(D4Interpolants i);
    static float emissiveMask(float4 uv0, D4Interpolants i);
    static float frost(float frost, MonsterUvs uv);
    static float2 roughnessUv(float4 uv0, D4Interpolants i);
}

/// The frost off the subsurface; the emissive mask on the material's choice of the first
/// two UV sets.
public struct MonsterSkinPlain : IMonsterSkinVariant
{
    public static float vertexMask(D4Interpolants i) { return i.texcoord11().z; }
    public static float emissiveMask(float4 uv0, D4Interpolants i)
    {
        return d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
    }
    public static float frost(float frost, MonsterUvs uv) { return frost * (1.0 - d4Sample(tex145, uv.subsurface).x); }
    public static float2 roughnessUv(float4 uv0, D4Interpolants i) { return uv0.xy; }
};

/// Blood, frost (off the subsurface), wetness, the hit flash and the highlight over the
/// albedo; the override colour on the rim before the flash; darker once dead.
public struct MonsterSkin<L : IMonsterLayout, O : IMonsterOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i) { return MonsterSkinWith<L, O, MonsterSkinPlain>.evaluate(i); }
};

/// The skin on the variant @p X.
public struct MonsterSkinWith<L : IMonsterLayout, O : IMonsterOpacity, X : IMonsterSkinVariant> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = X.vertexMask(i);

        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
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

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = X.emissiveMask(uv0, i);
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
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
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = X.frost(saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                       saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))),
                              uv) *
                      d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = O.color(lerp(color, mat(BloodColor).xyz, blood), uv);
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float highlightFresnel = exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * highlightFresnel;

        // Dead: darker over the darkening's duration, unless held off.
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(d4Sample(roughness, X.roughnessUv(uv0, i)).x, 0.100000001, blood) *
                      (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         O.emission((proximity * flashBoosted + glow) +
                                        ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                            (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017), uv)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
