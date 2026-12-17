// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The bosses' own surfaces: the vampire (`boss_vampire_vertAnim`), a skin with a tint
// map and a second, fresnel-weighted emissive layer, and no frost.

#include "prelude.slangh"

/// The dissolve's swipe at most, and the least that shows.
static const float kVampireSwipeMax = 0.99;
static const float kVampireShown = 0.01;

/// Metal and albedo in TEXCOORD11, the normal in 12's zw, the translucency in 14's zw,
/// the emissive map in 15, the emissive colour in 16, the subsurface mask and AO in 18.
public struct BossVampireLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord11(), u.maps.metal, u.maps.albedo);
        u.maps.normal = i.texcoord12().zw;
        u.translucency = i.texcoord14().zw;
        u.maps.emissive = i.texcoord15().xy;
        u.maps.emissiveColor = i.texcoord16().xy;
        split(i.texcoord18(), u.subsurface, u.maps.ao);
        return u;
    }
};

/// The second, emissive layer: its map (at @p uvLayer's xy, or zw by the switch) masked,
/// weighted by the mapped normal's fresnel; with the tint map it says where the albedo
/// takes the tint colour (x). y is the layer's glow.
float2 bossTintLayer(float3 viewDir, float3 viewNormal, float2 uvTint, float4 uvLayer, float2 uvMask)
{
    float layerFresnel = actor::fresnel(dot(viewDir, normalize(viewNormal)), mat(FresnelDoubleSided), mat(FresnelPower),
                                        mat(FresnelSlope));
    layerFresnel = invertBy(layerFresnel, asSwitch(mat(FresnelInverse)));
    float tintMap = saturate(sampleMapWith(actor::colorTintMap, dissolveSampler, uvTint).x * mat(ColorTintIntensity));
    float layer = sampleMapWith(actor::tintLayerMap, dissolveSampler, mat(ZSwitchUVsetsEmissive1) == UvSet.Second ?
                                uvLayer.zw : uvLayer.xy).x;
    float mask = sampleMapWith(emissiveMaskMap, dissolveSampler, uvMask).x;
    float masked = mask * layer;
    return float2((max(tintMap, masked) * mask) * mat(EmissiveToAlbedoLerp), (masked * layerFresnel) *
                  mat(EmissiveMultiplier));
}

/// What sets a vampire program apart: its maps' UVs, the override colour and rim glow, and
/// what its alpha test compares.
public interface IBossVampireVariant
{
    static MonsterUvs uvs(Interpolants i);
    static float2 tintUv(Interpolants i);
    static float2 maskUv(Interpolants i);
    static float3 albedo(float3 albedo, float4 over, float glow);
    static float emission(float emission, float glow);
    static float alpha(float albedoAlpha, Interpolants i);
}

struct BossVampirePlainUvs
{
    float2 tint, tintSecond, mask, maskSecond;
    [ForceInline] __init(Interpolants i)
    {
        tint = i.texcoord16().xy;
        tintSecond = i.texcoord17().xy;
        split(i.texcoord19(), mask, maskSecond);
    }
};

public struct BossVampirePlain : IBossVampireVariant
{
    public static MonsterUvs uvs(Interpolants i) { return BossVampireLayout.uvs(i); }
    public static float2 tintUv(Interpolants i)
    {
        BossVampirePlainUvs uv = BossVampirePlainUvs(i);
        return mat(ZSwitchUVsetsColor1) == UvSet.Second ? uv.tintSecond : uv.tint;
    }
    public static float2 maskUv(Interpolants i)
    {
        BossVampirePlainUvs uv = BossVampirePlainUvs(i);
        return mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv.maskSecond : uv.mask;
    }
    public static float3 albedo(float3 albedo, float4 over, float glow) { return lerp(albedo, over.xyz, over.w *
                                                                                      glow); }
    public static float emission(float emission, float glow) { return emission + glow; }
    public static float alpha(float albedoAlpha, Interpolants i) { return albedoAlpha; }
};

struct BossVampireDissolveUvs
{
    float2 dissolveSecond, metal, albedo, normal, emissive, emissiveColor, tint, tintSecond, ao, mask;
    float2 maskSecond, dissolve;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord11(), dissolveSecond, metal);
        albedo = i.texcoord12().xy;
        normal = i.texcoord13().xy;
        emissive = i.texcoord15().xy;
        split(i.texcoord16(), emissiveColor, tintSecond);
        tint = i.texcoord16().xy;
        split(i.texcoord18(), ao, mask);
        split(i.texcoord19(), maskSecond, dissolve);
    }
};

/// `boss_vampire_vertAnim_dissolve`: its maps moved, no override colour or rim glow, and
/// the alpha test passing where the dissolve map, raised by the dissolve, clears 1%.
public struct BossVampireDissolve : IBossVampireVariant
{
    public static MonsterUvs uvs(Interpolants i)
    {
        BossVampireDissolveUvs uv = BossVampireDissolveUvs(i);
        MonsterUvs u = (MonsterUvs)0;
        u.maps.metal = uv.metal;
        u.maps.albedo = uv.albedo;
        u.maps.normal = uv.normal;
        u.maps.emissive = uv.emissive;
        u.maps.emissiveColor = uv.emissiveColor;
        u.maps.ao = uv.ao;
        return u;
    }
    public static float2 tintUv(Interpolants i)
    {
        BossVampireDissolveUvs uv = BossVampireDissolveUvs(i);
        return mat(ZSwitchUVsetsColor1) == UvSet.Second ? uv.tintSecond : uv.tint;
    }
    public static float2 maskUv(Interpolants i)
    {
        BossVampireDissolveUvs uv = BossVampireDissolveUvs(i);
        return mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv.maskSecond : uv.mask;
    }
    public static float3 albedo(float3 albedo, float4 over, float glow) { return albedo; }
    public static float emission(float emission, float glow) { return emission; }
    public static float alpha(float albedoAlpha, Interpolants i)
    {
        BossVampireDissolveUvs uvs = BossVampireDissolveUvs(i);
        float2 uv = mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? uvs.dissolveSecond : uvs.dissolve;
        float dissolve = min(max(sampleMap(actor::dissolveSwipeMap, uv).x, 0.0), kVampireSwipeMax);
        return min(max((mat(AlphaDissolve) - 1.0) + dissolve, 0.0), 1.0) >= kVampireShown ? 1.0 : 0.0;
    }
};

public struct BossVampire : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i) { return BossVampireWith<BossVampirePlain>.evaluate(i); }
};

struct BossVampireWithUvs
{
    float4 layer;
    float2 roughness;
    [ForceInline] __init(Interpolants i)
    {
        layer = i.texcoord15();
        roughness = i.texcoord20().xy;
    }
};

/// `boss_vampire_vertAnim`: the albedo tinted where a tint map or the masked second
/// emissive layer says, the layer's fresnel-weighted glow joining the emission; blood,
/// the flash and wetness; the override colour last, its glow after the exposure.
public struct BossVampireWith<V : IBossVampireVariant> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        BossVampireWithUvs uvs = BossVampireWithUvs(i);
        MonsterUvs uv = V.uvs(i);
        actor::Pixel px = actor::Pixel(i);

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        float2 tintGlow = bossTintLayer(px.viewVec, viewNormal, V.tintUv(i), uvs.layer, V.maskUv(i));
        float tint = tintGlow.x, layerGlow = tintGlow.y;

        // Emission: the fresnel-weighted map and the colour.
        actor::Emissive em = actor::Emissive(layerGlow, px, uv.maps);

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float glow = px.glow(viewNormal);
        float4 over = actor::overrideColor();

        float3 color = lerp(sampleMap(albedo, uv.maps.albedo).xyz, mat(ColorTint).xyz, tint);
        color = em.over(color);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        actor::Surface s;
        s.albedo = V.albedo(actor::darkenAndHighlight(color, death, highlight), over, glow);
        s.roughness = blood.roughness(max(sampleMap(roughness, uvs.roughness).x, tint)) *
                      wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = V.emission(actor::emitted(highlight, em.term() * blood.emissionScale() + hit.emission()), glow);
        s.visible = fadeKept(i);
        s.alpha = V.alpha(sampleMap(albedo, uv.maps.albedo).w, i);
        return s;
    }
};
