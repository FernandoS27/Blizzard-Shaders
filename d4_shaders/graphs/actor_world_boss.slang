// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world bosses (`worldboss_treasurebeast`, `worldBoss_abysslord`): the monster
// skin without blood, frost or the death darkening, lit by a mouse-over fresnel.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// `worldboss_treasurebeast`: metal and the subsurface mask in TEXCOORD10, albedo and
/// AO in 11, the normal and the translucency in 12, the emissive maps in 13.
public struct WorldBossLayoutSubsurface : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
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
    public static MonsterUvs uvs(Interpolants i)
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
        return float2(0.0, sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x);
    }
    public static float3 albedo(float3 albedo, float tint) { return albedo; }
    public static float rough(float4 uv0, float tint, Interpolants i) { return sampleMap(roughness, uv0.xy).x; }
};

/// `worldboss_wanderingDeath`: the vampire's tint and second layer (its map on TEXCOORD13,
/// the tint map on 14 or 15, the mask on 17's zw or 18's xy), the tint raising the
/// roughness (on 18's zw).
public struct WorldBossLayerTint : IWorldBossLayer
{
    public static float2 layer(float3 viewDir, float3 viewNormal, float4 uv0, Interpolants i)
    {
        return bossTintLayer(viewDir, viewNormal, mat(ZSwitchUVsetsColor1) == UvSet.Second ? i.texcoord15().xy : i.texcoord14().xy, i.texcoord13(),
                             mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord18().xy : i.texcoord17().zw);
    }
    public static float3 albedo(float3 albedo, float tint) { return lerp(albedo, mat(ColorTint).xyz, tint); }
    public static float rough(float4 uv0, float tint, Interpolants i)
    {
        return max(sampleMap(roughness, i.texcoord18().zw).x, tint);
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
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 layer = X.layer(viewVec, viewNormal, uv0, i);
        float mask = layer.y;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalness = sampleMap(metal, uv.metal).x;
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();

        float3 color = lerp(X.albedo(sampleMap(albedo, uv.albedo).xyz, layer.x), emColor, emLerp);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlight = exp2((hitFlash.y * mat(MouseOverFresnelMultiplier)) * log2(1.0 - abs(dot(viewVec, normalize(viewNormal)))));
        float emission = hit.emission() + (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = lerp((highlight * 0.25) * actor::highlightColor() + color, over.xyz, over.w * glow);
        s.roughness = X.rough(uv0, layer.x, i) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (emission + (highlight * (1.0 - emission)) * lumaRec709(actor::highlightColor())) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
