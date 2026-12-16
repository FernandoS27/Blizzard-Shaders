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
        float facing = clamp(d4Pow(max(dot(normalize(float3(-obj.x, -obj.y, 1.5 - obj.z)), i.texcoord11().xyz), 0.0), 0.5),
                             0.0, 1.0) * 0.949999988 + 0.0500000007;
        return (d4Pow(throb * max((0.800000012 - dist) * 1.25, 0.0), 4.0) * 1.5) * facing;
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
                                        d4BloodEmissionScale(f.blood),
                                    f.gDotV, i);
        float rim = 1.0 - abs(f.gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * d4PvpTint();
        float glow = d4ActorRimGlow(normalize(f.nv), f.height);
        float4 over = d4ActorOverrideColor();
        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, f.emColor, f.emLerp);
        color = N.blood(color, f.blood, i);
        color = d4PvpTinted(color, pvp);
        color = lerp(color, over.xyz, over.w * glow);
        color = monsterFlashWet(f, color, i);
        color = d4Frosted(color, f.frost);
        float3 highlight = d4ActorHighlight(f.gDotV);
        float roughWet = d4BloodiedRoughness(d4Sample(roughness, uv0).x, f.blood) * d4WetRoughness(f.metalness, f.wet);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, f.death, highlight);
        s.roughness = d4FrostedRoughness(roughWet, f.frost);
        s.metal = d4FrostedMetal(f.metalness, f.frost);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = mul(f.nf, f.tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((glow + emissive) + f.proximity * f.flashBoosted) + (d4PvpTint() * rim2) * mat(PvPGlowIntensity)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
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
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float3 n = d4UnpackNormal(d4Sample(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float mask = d4Sample(tex86, uvEm).x;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frost = (d4FrostCoverFlat(vertexMask, obj, uv0.xy) * (1.0 - subsurface)) * d4ActorSurfaceState().y;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = O.color(lerp(color, mat(BloodColor).xyz, blood), uv);
        float emissive = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                         d4BloodEmissionScale(blood);
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * d4PvpTint();
        color = d4PvpTinted(color, pvp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        color = d4Frosted(color, frost);
        float3 highlight = d4HighlightColor() * highlightFresnel;

        // Dead: darker over the darkening's duration, unless held off.
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4BloodiedRoughness(d4Sample(roughness, uv0.xy).x, blood) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         O.emission(((glow + emissive) + (d4PvpTint() * rim2) * mat(PvPGlowIntensity)) +
                                        hit.emission(), uv)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = O.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
