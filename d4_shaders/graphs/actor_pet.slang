// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The pets' surfaces (`pet_opaque`, its alpha test and motion blur): the dissolving
// monster's order, with a hostile player's tint.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and the emissive map in TEXCOORD12, AO and albedo in 13, the normal and the
/// emissive colour in 14.
public struct PetLayoutOpaque : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = MonsterLayoutOpaque.uvs(i);
        u.emissive = i.texcoord12().zw;
        u.ao = i.texcoord13().xy;
        return u;
    }
};

/// A glow of the pet's own: what it adds to the emission and to the colour under the blood.
public interface IPetGlow
{
    static float emissive(float emissive, float gDotV, D4Interpolants i);
    static float3 blood(float3 color, float blood, D4Interpolants i);
}

public struct PetGlowNone : IPetGlow
{
    public static float emissive(float emissive, float gDotV, D4Interpolants i) { return emissive; }
    public static float3 blood(float3 color, float blood, D4Interpolants i)
    {
        return lerp(color, mat(BloodColor).xyz, blood);
    }
};

/// The necromancer's skeleton: a throbbing light 1.5 up the object's axis, on the faces
/// that look at it, brighter at grazing angles and tinting the colour blue-green.
public struct PetGlowNecro : IPetGlow
{
    static float light(D4Interpolants i)
    {
        float3 obj = i.texcoord7().xyz;
        float dz = obj.z - 1.5;
        float dist = sqrt((obj.y * obj.y + obj.x * obj.x) + dz * dz);
        float throb = (clamp(sin(d4Time() * 3.0), -1.0, 1.0) + 1.0) * asfloat(0x3E19999Cu) + 0.899999976;
        float facing = clamp(exp2(log2(max(dot(normalize(float3(-obj.x, -obj.y, 1.5 - obj.z)), i.texcoord11().xyz), 0.0)) * 0.5),
                             0.0, 1.0) * 0.949999988 + 0.0500000007;
        return (exp2(log2(throb * max((0.800000012 - dist) * 1.25, 0.0)) * 4.0) * 1.5) * facing;
    }
    public static float emissive(float emissive, float gDotV, D4Interpolants i)
    {
        float hl = 1.0 - gDotV;
        return ((hl * hl) * 4.0 + 0.699999988) * light(i) + emissive;
    }
    public static float3 blood(float3 color, float blood, D4Interpolants i)
    {
        float l = light(i);
        float3 d = (mat(BloodColor).xyz - color) * blood;
        return float3(d.x + color.x, (color.y + l * 1.59383404) + d.y, (color.z + l * 2.0) + d.z);
    }
};

/// `pet_opaque`: the PvP tint after the blood and the override colour on the rim of the
/// unfrosted normal, both before the flash; the PvP rim glows last in the emission.
public struct PetOpaque<L : IMonsterLayout, O : IMonsterOpacity, N : IPetGlow> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        float2 uv0 = i.texcoord8().xy;

        float emissive = N.emissive(((mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier)) *
                                        (1.0 - clamp(f.blood, 0.0, 1.0) * 0.920000017),
                                    f.gDotV, i);
        float rim = 1.0 - abs(f.gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * d4PvpTint();
        float glow = d4ActorRimGlow(normalize(f.nv), f.height);
        float4 over = d4ActorOverrideColor();
        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, f.emColor, f.emLerp);
        color = N.blood(color, f.blood, i);
        color = lerp(color, float3(0.5, 0.00999999978, 0.00999999978), pvp);
        color = lerp(color, over.xyz, over.w * glow);
        color = monsterFlashWet(f, color, i);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), f.frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - f.gDotV) * mat(ChrHighlightFresnelPower));
        float roughWet = lerp(d4Sample(roughness, uv0).x, 0.100000001, f.blood) *
                         (f.wet * (f.metalness * 0.0840000138 - 0.280000031) + 1.0);
        float metalSat = saturate(f.metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, f.death));
        s.roughness = lerp(roughWet, 0.800000012, f.frost);
        s.metal = metalSat - metalSat * f.frost;
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = mul(f.nf, f.tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((glow + emissive) + f.proximity * f.flashBoosted) + (d4PvpTint() * rim2) * mat(PvPGlowIntensity)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};

/// `pet_opaque_skin`: the monster skin with the PvP tint after the blood, its rim
/// glowing in the emission before the flash.
public struct PetSkin<L : IMonsterLayout, O : IMonsterOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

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
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float mask = d4Sample(tex86, uvEm).x;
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

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0));
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frost = ((saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                 saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)))) *
                       (1.0 - subsurface)) *
                      d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = O.color(lerp(color, mat(BloodColor).xyz, blood), uv);
        float emissive = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                         (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017);
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * d4PvpTint();
        color = lerp(color, float3(0.5, 0.00999999978, 0.00999999978), pvp);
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
        s.roughness = lerp(d4Sample(roughness, uv0.xy).x, 0.100000001, blood) *
                      (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = metalSat - metalSat * frost;
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         O.emission(((glow + emissive) + (d4PvpTint() * rim2) * mat(PvPGlowIntensity)) +
                                        proximity * flashBoosted, uv)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
