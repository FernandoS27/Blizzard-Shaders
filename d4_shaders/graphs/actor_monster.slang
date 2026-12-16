// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' skin (`monster_opaque_skin` and its alpha-test, double-sided,
// dissolve and layered-dissolve variants): one normal map, a subsurface mask and
// the death darkening.

implementing d4_shaders;
using namespace diablo4;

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
    static MonsterUvs uvs(Interpolants i);
}

/// Metal and the subsurface mask in TEXCOORD12, albedo and AO in 13, the normal and
/// the translucency in 14, the emissive maps in 15.
public struct MonsterLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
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
        float4 objectPos = i.texcoord7();
        u.dissolveNoise = actor::boundsCylinderUv(objectPos);
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// `_dissolve_UVSet1`: the dissolve's maps on UV sets of their own, the swipe's in
/// TEXCOORD12's zw, so each map after moves up.
public struct MonsterLayoutSkinUvDissolve : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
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
    public static MonsterUvs uvs(Interpolants i)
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
        float4 objectPos = i.texcoord7();
        float method = mat(DissolveUVMethod);
        u.dissolveSwipe = method == LayerUv.First ? i.texcoord17().xy
                        : method == LayerUv.Second ? i.texcoord12().xy
                        : actor::boundsCylinderUv(objectPos);
        return u;
    }
};

/// The skin's translucency: the translucency map, kept above a floor, tints the hero
/// translucency colour where the subsurface mask is set.
public struct MonsterTranslucency<L : IMonsterLayout> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float t = saturate(max(sampleMap(tex104, L.uvs(i).translucency).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * t;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, L.uvs(i).subsurface).x > 0.5; }
};

/// What a monster's alpha test compares, and what its dissolve lays over the bloodied
/// colour and adds to the emission.
public interface IMonsterOpacity
{
    static float alpha(float albedoAlpha, MonsterUvs uv, Interpolants i);
    static float3 color(float3 bloodied, MonsterUvs uv);
    static float emission(float emission, MonsterUvs uv);
}

public struct MonsterOpacityAlbedo : IMonsterOpacity
{
    public static float alpha(float albedoAlpha, MonsterUvs uv, Interpolants i) { return albedoAlpha; }
    public static float3 color(float3 bloodied, MonsterUvs uv) { return bloodied; }
    public static float emission(float emission, MonsterUvs uv) { return emission; }
};

/// `_dissolve`: the albedo's alpha eaten by a noise as the dissolve runs, and cut by a
/// swipe map.
public struct MonsterOpacityDissolve : IMonsterOpacity
{
    public static float alpha(float albedoAlpha, MonsterUvs uv, Interpolants i)
    {
        float noise = sampleMapWith(tex46, dissolveNoiseSampler, uv.dissolveNoise).x;
        float eaten = saturate((mat(CharacterDissolve) * 2.0 - 1.0) + saturate(noise));
        float swipe = sampleMapWith(tex94, dissolveSampler, uv.dissolveSwipe).x;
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
                        sampleMap(tex94, uv.dissolveSwipe).x * sampleMap(tex97, uv.dissolveNoise).x);
    }
    static float inner(MonsterUvs uv) { return dissolve(uv) + (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness)); }

    public static float alpha(float albedoAlpha, MonsterUvs uv, Interpolants i)
    {
        return asSwitch(dissolve(uv)) * albedoAlpha;
    }
    public static float3 color(float3 bloodied, MonsterUvs uv)
    {
        float first = asSwitch(dissolve(uv) + mat(DissolveLayer1Thickness));
        float second = asSwitch(inner(uv));
        float skin = asSwitch(inner(uv) + mat(DissolveLayer3Thickness));
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first),
                           mat(DissolveLayer3Color).xyz, second);
        return lerp(band, bloodied, skin);
    }
    public static float emission(float emission, MonsterUvs uv)
    {
        return emission + mat(DissolveEmissiveIntensity) * (1.0 - asSwitch(inner(uv)));
    }
};

/// Where the skin's variants part: the vertex mask, the emissive mask, what the frost
/// spares and the roughness map's UV.
public interface IMonsterSkinVariant
{
    static float vertexMask(Interpolants i);
    static float emissiveMask(float4 uv0, Interpolants i);
    static float frost(float frost, MonsterUvs uv);
    static float2 roughnessUv(float4 uv0, Interpolants i);
}

/// The frost off the subsurface; the emissive mask on the material's choice of the first
/// two UV sets.
public struct MonsterSkinPlain : IMonsterSkinVariant
{
    public static float vertexMask(Interpolants i) { return i.texcoord11().z; }
    public static float emissiveMask(float4 uv0, Interpolants i)
    {
        return sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
    }
    public static float frost(float frost, MonsterUvs uv) { return frost * (1.0 - sampleMap(tex145, uv.subsurface).x); }
    public static float2 roughnessUv(float4 uv0, Interpolants i) { return uv0.xy; }
};

/// Blood, frost (off the subsurface), wetness, the hit flash and the highlight over the
/// albedo; the override colour on the rim before the flash; darker once dead.
public struct MonsterSkin<L : IMonsterLayout, O : IMonsterOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i) { return MonsterSkinWith<L, O, MonsterSkinPlain>.evaluate(i); }
};

/// The skin on the variant @p X.
public struct MonsterSkinWith<L : IMonsterLayout, O : IMonsterOpacity, X : IMonsterSkinVariant> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = X.vertexMask(i);

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = X.emissiveMask(uv0, i);
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(X.frost(actor::frostCoverFlat(vertexMask, objectPos, uv0.xy), uv) * actor::surfaceState().y);

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = O.color(blood.albedo(color), uv);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        // Dead: darker over the darkening's duration, unless held off.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, X.roughnessUv(uv0, i)).x) *
                      wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         O.emission((hit.emission() + glow) +
                                        ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                            blood.emissionScale(), uv)) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
