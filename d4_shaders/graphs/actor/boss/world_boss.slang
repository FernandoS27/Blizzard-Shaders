// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world bosses (`worldboss_treasurebeast`, `worldBoss_abysslord`): the monster
// skin without blood, frost or the death darkening, lit by a mouse-over fresnel.

#include "prelude.slangh"
__include "graphs/actor/boss/vampire";

/// `worldboss_treasurebeast`: metal and the subsurface mask in TEXCOORD10, albedo and
/// AO in 11, the normal and the translucency in 12, the emissive maps in 13.
public struct WorldBossLayoutSubsurface : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord10(), u.maps.metal, u.subsurface);
        split(i.texcoord11(), u.maps.albedo, u.maps.ao);
        split(i.texcoord12(), u.maps.normal, u.translucency);
        split(i.texcoord13(), u.maps.emissive, u.maps.emissiveColor);
        return u;
    }
};

/// `worldBoss_abysslord`: no subsurface mask, so each map after moves down.
public struct WorldBossLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord10(), u.maps.metal, u.maps.ao);
        split(i.texcoord11(), u.maps.albedo, u.maps.normal);
        split(i.texcoord12(), u.translucency, u.maps.emissive);
        u.maps.emissiveColor = i.texcoord13().xy;
        return u;
    }
};

/// Translucent everywhere: the skin's colour without the subsurface mask.
public struct WorldBossTranslucency<L : IMonsterLayout> : IActorTranslucency
{
    public static float3 color(Interpolants i) { return MonsterTranslucency<L>.color(i); }
};

/// What stands for a world boss's emissive mask (y), and what tints its albedo (x) and
/// raises its roughness.
public interface IWorldBossLayer
{
    static float2 layer(float3 viewDir, float3 viewNormal, float4 uv0, Interpolants i);
    static float3 albedo(float3 albedo, float tint);
    static float rough(float4 uv0, float tint, Interpolants i);
}

/// The emissive mask on the first UV sets; no tint.
public struct WorldBossLayerNone : IWorldBossLayer
{
    public static float2 layer(float3 viewDir, float3 viewNormal, float4 uv0, Interpolants i)
    {
        return float2(0.0, sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x);
    }
    public static float3 albedo(float3 albedo, float tint) { return albedo; }
    public static float rough(float4 uv0, float tint, Interpolants i) { return sampleMap(roughness, uv0.xy).x; }
};

struct WorldBossLayerTintUvs
{
    float4 layer;
    float2 tint, tintSecond, mask, maskSecond, roughness;
    [ForceInline] __init(Interpolants i)
    {
        layer = i.texcoord13();
        tint = i.texcoord14().xy;
        tintSecond = i.texcoord15().xy;
        mask = i.texcoord17().zw;
        split(i.texcoord18(), maskSecond, roughness);
    }
};

/// `worldboss_wanderingDeath`: the vampire's tint and second layer (its map on TEXCOORD13,
/// the tint map on 14 or 15, the mask on 17's zw or 18's xy), the tint raising the
/// roughness (on 18's zw).
public struct WorldBossLayerTint : IWorldBossLayer
{
    public static float2 layer(float3 viewDir, float3 viewNormal, float4 uv0, Interpolants i)
    {
        WorldBossLayerTintUvs uv = WorldBossLayerTintUvs(i);
        return bossTintLayer(viewDir, viewNormal, mat(ZSwitchUVsetsColor1) == UvSet.Second ? uv.tintSecond :
                             uv.tint, uv.layer,
                             mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv.maskSecond : uv.mask);
    }
    public static float3 albedo(float3 albedo, float tint) { return lerp(albedo, mat(ColorTint).xyz, tint); }
    public static float rough(float4 uv0, float tint, Interpolants i)
    {
        WorldBossLayerTintUvs uv = WorldBossLayerTintUvs(i);
        return max(sampleMap(roughness, uv.roughness).x, tint);
    }
};

/// `worldboss_wanderingDeath`: metal and albedo in TEXCOORD8, the normal in 9's xy, the
/// translucency in 12's zw, the emissive maps in 13 and 14, the subsurface mask in 16's
/// zw and AO in 17's xy.
public struct WorldBossLayoutWanderingDeath : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord8(), u.maps.metal, u.maps.albedo);
        u.maps.normal = i.texcoord9().xy;
        u.translucency = i.texcoord12().zw;
        u.maps.emissive = i.texcoord13().xy;
        u.maps.emissiveColor = i.texcoord14().xy;
        u.subsurface = i.texcoord16().zw;
        u.maps.ao = i.texcoord17().xy;
        return u;
    }
};

public struct WorldBoss<L : IMonsterLayout> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i) { return WorldBossWith<L, WorldBossLayerNone>.evaluate(i); }
};

/// The flash, wetness and the override colour over the emissive-lerped albedo; the
/// highlight's fresnel off the mapped normal, its luma pulling the emission to one.
public struct WorldBossWith<L : IMonsterLayout, X : IWorldBossLayer> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        actor::Pixel px = actor::Pixel(i);

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 layer = X.layer(px.viewVec, viewNormal, px.uv0, i);
        float mask = layer.y;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalness = sampleMap(metal, uv.maps.metal).x;
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        float3 color = em.over(X.albedo(sampleMap(albedo, uv.maps.albedo).xyz, layer.x));
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlight = exp2((hitFlash.y * mat(MouseOverFresnelMultiplier)) *
                               log2(1.0 - abs(dot(px.viewVec, normalize(viewNormal)))));
        float emission = hit.emission() + em.term();

        actor::Surface s;
        s.albedo = rim.over((highlight * kHighlightWeight) * actor::highlightColor() + color);
        s.roughness = X.rough(px.uv0, layer.x, i) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (emission + (highlight * (1.0 - emission)) * lumaRec709(actor::highlightColor())) /
                         viewExposure() +
                     rim.glow;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
