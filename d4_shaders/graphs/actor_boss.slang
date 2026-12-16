// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The bosses' own surfaces: the vampire (`boss_vampire_vertAnim`), a skin with a tint
// map and a second, fresnel-weighted emissive layer, and no frost.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD11, the normal in 12's zw, the translucency in 14's zw,
/// the emissive map in 15, the emissive colour in 16, the subsurface mask and AO in 18.
public struct BossVampireLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord11().xy;
        u.albedo = i.texcoord11().zw;
        u.normal = i.texcoord12().zw;
        u.translucency = i.texcoord14().zw;
        u.emissive = i.texcoord15().xy;
        u.emissiveColor = i.texcoord16().xy;
        u.subsurface = i.texcoord18().xy;
        u.ao = i.texcoord18().zw;
        return u;
    }
};

/// The second, emissive layer: its map (at @p uvLayer's xy, or zw by the switch) masked,
/// weighted by the mapped normal's fresnel; with the tint map it says where the albedo
/// takes the tint colour (x). y is the layer's glow.
float2 bossTintLayer(float3 viewDir, float3 viewNormal, float2 uvTint, float4 uvLayer, float2 uvMask)
{
    float layerFresnel = d4ActorFresnel(dot(viewDir, normalize(viewNormal)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
    layerFresnel = d4InvertBy(layerFresnel, d4Switch(mat(FresnelInverse)));
    float tintMap = saturate(d4SampleWith(tex11, dissolveSampler, uvTint).x * mat(ColorTintIntensity));
    float layer = d4SampleWith(tex201, dissolveSampler, mat(ZSwitchUVsetsEmissive1) == 1.0 ? uvLayer.zw : uvLayer.xy).x;
    float mask = d4SampleWith(tex86, dissolveSampler, uvMask).x;
    float masked = mask * layer;
    return float2((max(tintMap, masked) * mask) * mat(EmissiveToAlbedoLerp), (masked * layerFresnel) * mat(EmissiveMultiplier));
}

/// What sets a vampire program apart: its maps' UVs, the override colour and rim glow, and
/// what its alpha test compares.
public interface IBossVampireVariant
{
    static MonsterUvs uvs(D4Interpolants i);
    static float2 tintUv(D4Interpolants i);
    static float2 maskUv(D4Interpolants i);
    static float3 albedo(float3 albedo, float4 over, float glow);
    static float emission(float emission, float glow);
    static float alpha(float albedoAlpha, D4Interpolants i);
}

public struct BossVampirePlain : IBossVampireVariant
{
    public static MonsterUvs uvs(D4Interpolants i) { return BossVampireLayout.uvs(i); }
    public static float2 tintUv(D4Interpolants i)
    {
        return mat(ZSwitchUVsetsColor1) == 1.0 ? i.texcoord17().xy : i.texcoord16().xy;
    }
    public static float2 maskUv(D4Interpolants i)
    {
        return mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord19().zw : i.texcoord19().xy;
    }
    public static float3 albedo(float3 albedo, float4 over, float glow) { return lerp(albedo, over.xyz, over.w * glow); }
    public static float emission(float emission, float glow) { return emission + glow; }
    public static float alpha(float albedoAlpha, D4Interpolants i) { return albedoAlpha; }
};

/// `boss_vampire_vertAnim_dissolve`: its maps moved, no override colour or rim glow, and
/// the alpha test passing where the dissolve map, raised by the dissolve, clears 1%.
public struct BossVampireDissolve : IBossVampireVariant
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord11().zw;
        u.albedo = i.texcoord12().xy;
        u.normal = i.texcoord13().xy;
        u.emissive = i.texcoord15().xy;
        u.emissiveColor = i.texcoord16().xy;
        u.ao = i.texcoord18().xy;
        return u;
    }
    public static float2 tintUv(D4Interpolants i)
    {
        return mat(ZSwitchUVsetsColor1) == 1.0 ? i.texcoord16().zw : i.texcoord16().xy;
    }
    public static float2 maskUv(D4Interpolants i)
    {
        return mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord19().xy : i.texcoord18().zw;
    }
    public static float3 albedo(float3 albedo, float4 over, float glow) { return albedo; }
    public static float emission(float emission, float glow) { return emission; }
    public static float alpha(float albedoAlpha, D4Interpolants i)
    {
        float2 uv = mat(ZSwitchUVsetsUVDissolve) == 1.0 ? i.texcoord11().xy : i.texcoord19().zw;
        float dissolve = min(max(d4Sample(tex94, uv).x, 0.0), 0.99000001);
        return min(max((mat(AlphaDissolve) - 1.0) + dissolve, 0.0), 1.0) >= 0.00999999978 ? 1.0 : 0.0;
    }
};

public struct BossVampire : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i) { return BossVampireWith<BossVampirePlain>.evaluate(i); }
};

/// `boss_vampire_vertAnim`: the albedo tinted where a tint map or the masked second
/// emissive layer says, the layer's fresnel-weighted glow joining the emission; blood,
/// the flash and wetness; the override colour last, its glow after the exposure.
public struct BossVampireWith<V : IBossVampireVariant> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = V.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        float2 tintGlow = bossTintLayer(v, nv, V.tintUv(i), i.texcoord15(), V.maskUv(i));
        float tint = tintGlow.x, layerGlow = tintGlow.y;

        // Emission: the fresnel-weighted map and the colour.
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * layerGlow + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, mat(ColorTint).xyz, tint);
        color = lerp(color, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

        D4ActorSurface s;
        s.albedo = V.albedo(d4DarkenAndHighlight(color, death, highlight), over, glow);
        s.roughness = d4BloodiedRoughness(max(d4Sample(roughness, i.texcoord20().xy).x, tint), blood) *
                      d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = V.emission(mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                    ((mat(EmissiveTextureMultiplier) * (emMap + layerGlow)) * mat(EmissiveMultiplier)) *
                                            d4BloodEmissionScale(blood) +
                                        hit.emission()) /
                                    d4Exposure(tex151, exposureSampler),
                                glow);
        s.visible = d4FadeKept(i);
        s.alpha = V.alpha(d4Sample(albedo, uv.albedo).w, i);
        return s;
    }
};
