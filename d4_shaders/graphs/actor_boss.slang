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
float2 bossTintLayer(float3 v, float3 nv, float2 uvTint, float4 uvLayer, float2 uvMask)
{
    float layerFresnel = d4ActorFresnel(dot(v, normalize(nv)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
    layerFresnel = saturate(ceil(mat(FresnelInverse))) * (layerFresnel * -2.0 + 1.0) + layerFresnel;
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
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();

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

        float2 tintGlow = bossTintLayer(v, nv, V.tintUv(i), i.texcoord15(), V.maskUv(i));
        float tint = tintGlow.x, layerGlow = tintGlow.y;

        // Emission: the fresnel-weighted map and the colour.
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * layerGlow + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, mat(ColorTint).xyz, tint);
        color = lerp(color, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

        D4ActorSurface s;
        s.albedo = V.albedo(mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death)), over, glow);
        s.roughness = lerp(max(d4Sample(roughness, i.texcoord20().xy).x, tint), 0.100000001, blood) *
                      (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = V.emission(mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                    ((mat(EmissiveTextureMultiplier) * (emMap + layerGlow)) * mat(EmissiveMultiplier)) *
                                            (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                                        proximity * flashBoosted) /
                                    d4Exposure(tex151, exposureSampler),
                                glow);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = V.alpha(d4Sample(albedo, uv.albedo).w, i);
        return s;
    }
};
