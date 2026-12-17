// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' skin (`monster_opaque_skin` and its alpha-test, double-sided,
// dissolve and layered-dissolve variants): one normal map, a subsurface mask and
// the death darkening.

#include "prelude.slangh"

/// `_dissolve_UVSet1`: the dissolve's maps on UV sets of their own, the swipe's in
/// TEXCOORD12's zw, so each map after moves up.
public struct MonsterLayoutSkinUvDissolve : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u;
        split(i.texcoord12(), u.maps.metal, u.dissolveSwipe);
        split(i.texcoord13(), u.subsurface, u.maps.albedo);
        split(i.texcoord14(), u.maps.ao, u.maps.normal);
        split(i.texcoord15(), u.translucency, u.maps.emissive);
        split(i.texcoord16(), u.maps.emissiveColor, u.dissolveNoise);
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
        u.maps.metal = i.texcoord12().zw;
        split(i.texcoord13(), u.maps.albedo, u.dissolveNoise);
        split(i.texcoord14(), u.subsurface, u.maps.ao);
        split(i.texcoord15(), u.maps.normal, u.translucency);
        split(i.texcoord16(), u.maps.emissive, u.maps.emissiveColor);
        float4 objectPos = i.texcoord7();
        float method = mat(DissolveUVMethod);
        u.dissolveSwipe = method == LayerUv.First ? i.texcoord17().xy
                        : method == LayerUv.Second ? i.texcoord12().xy
                        : actor::boundsCylinderUv(objectPos);
        return u;
    }
};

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
        float noise = sampleMapWith(actor::dissolveMap, dissolveNoiseSampler, uv.dissolveNoise).x;
        float eaten = saturate(toSigned(mat(CharacterDissolve)) + saturate(noise));
        float swipe = sampleMapWith(actor::dissolveSwipeMap, dissolveSampler, uv.dissolveSwipe).x;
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
        return saturate(toSigned(mat(AlphaDissolve)) +
                        sampleMap(actor::dissolveSwipeMap, uv.dissolveSwipe).x * sampleMap(actor::dissolveNoiseMap, uv.dissolveNoise).x);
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

struct MonsterSkinPlainUvs
{
    [ForceInline] static float vertexMask(Interpolants i) { return i.texcoord11().z; }
};

/// The frost off the subsurface; the emissive mask on the material's choice of the first
/// two UV sets.
public struct MonsterSkinPlain : IMonsterSkinVariant
{
    public static float vertexMask(Interpolants i) { return MonsterSkinPlainUvs.vertexMask(i); }
    public static float emissiveMask(float4 uv0, Interpolants i)
    {
        return sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
    }
    public static float frost(float frost, MonsterUvs uv) { return frost * (1.0 - sampleMap(subsurfaceMaskMap, uv.subsurface).x); }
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
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = X.vertexMask(i);

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = X.emissiveMask(px.uv0, i);
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float height = actor::boundsHeight(px.objectPos);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));

        // Frost: an ice tint where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(X.frost(actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy), uv) *
                                          actor::surfaceState().y);

        float3 color = em.over(sampleMap(albedo, uv.maps.albedo).xyz);
        color = O.color(blood.albedo(color), uv);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        // Dead: darker over the darkening's duration, unless held off.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, X.roughnessUv(px.uv0, i)).x) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight,
                                    O.emission((hit.emission() + rim.glow) + em.term() * blood.emissionScale(), uv));
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.maps.albedo).w, uv, i);
        return s;
    }
};
