// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world bosses (`worldboss_treasurebeast`, `worldBoss_abysslord`): the monster
// skin without blood, frost or the death darkening, lit by a mouse-over fresnel.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// `worldboss_treasurebeast`: metal and the subsurface mask in TEXCOORD10, albedo and
/// AO in 11, the normal and the translucency in 12, the emissive maps in 13.
public struct WorldBossLayoutSubsurface : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord10().xy;
        u.subsurface = i.texcoord10().zw;
        u.albedo = i.texcoord11().xy;
        u.ao = i.texcoord11().zw;
        u.normal = i.texcoord12().xy;
        u.translucency = i.texcoord12().zw;
        u.emissive = i.texcoord13().xy;
        u.emissiveColor = i.texcoord13().zw;
        return u;
    }
};

/// `worldBoss_abysslord`: no subsurface mask, so each map after moves down.
public struct WorldBossLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord10().xy;
        u.ao = i.texcoord10().zw;
        u.albedo = i.texcoord11().xy;
        u.normal = i.texcoord11().zw;
        u.translucency = i.texcoord12().xy;
        u.emissive = i.texcoord12().zw;
        u.emissiveColor = i.texcoord13().xy;
        return u;
    }
};

/// Translucent everywhere: the skin's colour without the subsurface mask.
public struct WorldBossTranslucency<L : IMonsterLayout> : IActorTranslucency
{
    public static float3 color(D4Interpolants i) { return MonsterTranslucency<L>.color(i); }
};

/// What stands for a world boss's emissive mask (y), and what tints its albedo (x) and
/// raises its roughness.
public interface IWorldBossLayer
{
    static float2 layer(float3 viewDir, float3 viewNormal, float4 uv0, D4Interpolants i);
    static float3 albedo(float3 albedo, float tint);
    static float rough(float4 uv0, float tint, D4Interpolants i);
}

/// The emissive mask on the first UV sets; no tint.
public struct WorldBossLayerNone : IWorldBossLayer
{
    public static float2 layer(float3 viewDir, float3 viewNormal, float4 uv0, D4Interpolants i)
    {
        return float2(0.0, d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x);
    }
    public static float3 albedo(float3 albedo, float tint) { return albedo; }
    public static float rough(float4 uv0, float tint, D4Interpolants i) { return d4Sample(roughness, uv0.xy).x; }
};

/// `worldboss_wanderingDeath`: the vampire's tint and second layer (its map on TEXCOORD13,
/// the tint map on 14 or 15, the mask on 17's zw or 18's xy), the tint raising the
/// roughness (on 18's zw).
public struct WorldBossLayerTint : IWorldBossLayer
{
    public static float2 layer(float3 viewDir, float3 viewNormal, float4 uv0, D4Interpolants i)
    {
        return bossTintLayer(viewDir, viewNormal, mat(ZSwitchUVsetsColor1) == 1.0 ? i.texcoord15().xy : i.texcoord14().xy, i.texcoord13(),
                             mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord18().xy : i.texcoord17().zw);
    }
    public static float3 albedo(float3 albedo, float tint) { return lerp(albedo, mat(ColorTint).xyz, tint); }
    public static float rough(float4 uv0, float tint, D4Interpolants i)
    {
        return max(d4Sample(roughness, i.texcoord18().zw).x, tint);
    }
};

/// `worldboss_wanderingDeath`: metal and albedo in TEXCOORD8, the normal in 9's xy, the
/// translucency in 12's zw, the emissive maps in 13 and 14, the subsurface mask in 16's
/// zw and AO in 17's xy.
public struct WorldBossLayoutWanderingDeath : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord8().xy;
        u.albedo = i.texcoord8().zw;
        u.normal = i.texcoord9().xy;
        u.translucency = i.texcoord12().zw;
        u.emissive = i.texcoord13().xy;
        u.emissiveColor = i.texcoord14().xy;
        u.subsurface = i.texcoord16().zw;
        u.ao = i.texcoord17().xy;
        return u;
    }
};

public struct WorldBoss<L : IMonsterLayout> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i) { return WorldBossWith<L, WorldBossLayerNone>.evaluate(i); }
};

/// The flash, wetness and the override colour over the emissive-lerped albedo; the
/// highlight's fresnel off the mapped normal, its luma pulling the emission to one.
public struct WorldBossWith<L : IMonsterLayout, X : IWorldBossLayer> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 layer = X.layer(v, nv, uv0, i);
        float mask = layer.y;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 hf = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalness = d4Sample(metal, uv.metal).x;
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        float3 color = lerp(X.albedo(d4Sample(albedo, uv.albedo).xyz, layer.x), emColor, emLerp);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float highlight = exp2((hf.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(v, normalize(nv)))));
        float emission = hit.emission() + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = lerp((highlight * 0.25) * d4HighlightColor() + color, over.xyz, over.w * glow);
        s.roughness = X.rough(uv0, layer.x, i) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (emission + (highlight * (1.0 - emission)) * d4LumaRec709(d4HighlightColor())) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
