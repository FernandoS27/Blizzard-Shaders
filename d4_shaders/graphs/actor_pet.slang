// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The pets' surfaces (`pet_opaque`, its alpha test and motion blur): the dissolving
// monster's order, with a hostile player's tint.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and the emissive map in TEXCOORD12, AO and albedo in 13, the normal and the
/// emissive colour in 14.
public struct PetLayoutOpaque : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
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
    static float emissive(float emissive, float gDotV, Interpolants i);
    static float3 blood(float3 color, actor::Blood blood, Interpolants i);
}

public struct PetGlowNone : IPetGlow
{
    public static float emissive(float emissive, float gDotV, Interpolants i) { return emissive; }
    public static float3 blood(float3 color, actor::Blood blood, Interpolants i)
    {
        return blood.albedo(color);
    }
};

/// The necromancer's skeleton: a throbbing light 1.5 up the object's axis, on the faces
/// that look at it, brighter at grazing angles and tinting the colour blue-green.
public struct PetGlowNecro : IPetGlow
{
    static float light(Interpolants i)
    {
        float3 obj = i.texcoord7().xyz;
        float dz = obj.z - 1.5;
        float dist = sqrt((obj.y * obj.y + obj.x * obj.x) + dz * dz);
        float throb = (clamp(sin(scene::time() * 3.0), -1.0, 1.0) + 1.0) * asfloat(0x3E19999Cu) + 0.899999976;
        float facing = clamp(powExp2(max(dot(normalize(float3(-obj.x, -obj.y, 1.5 - obj.z)), i.texcoord11().xyz), 0.0), 0.5),
                             0.0, 1.0) * 0.949999988 + 0.0500000007;
        return (powExp2(throb * max((0.800000012 - dist) * 1.25, 0.0), 4.0) * 1.5) * facing;
    }
    public static float emissive(float emissive, float gDotV, Interpolants i)
    {
        float hl = 1.0 - gDotV;
        return ((hl * hl) * 4.0 + 0.699999988) * light(i) + emissive;
    }
    public static float3 blood(float3 color, actor::Blood blood, Interpolants i)
    {
        float l = light(i);
        float3 d = (mat(BloodColor).xyz - color) * blood.cover;
        return float3(d.x + color.x, (color.y + l * 1.59383404) + d.y, (color.z + l * 2.0) + d.z);
    }
};

/// `pet_opaque`: the PvP tint after the blood and the override colour on the rim of the
/// unfrosted normal, both before the flash; the PvP rim glows last in the emission.
public struct PetOpaque<L : IMonsterLayout, O : IMonsterOpacity, N : IPetGlow> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        float2 uv0 = i.texcoord8().xy;

        float emissive = N.emissive(((mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier)) *
                                        f.blood.emissionScale(),
                                    f.gDotV, i);
        float rim = 1.0 - abs(f.gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * actor::pvpTint();
        float glow = actor::rimGlow(normalize(f.viewNormal), f.height);
        float4 over = actor::overrideColor();
        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, f.emColor, f.emLerp);
        color = N.blood(color, f.blood, i);
        color = actor::pvpTinted(color, pvp);
        color = lerp(color, over.xyz, over.w * glow);
        color = monsterFlashWet(f, color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float roughWet = f.blood.roughness(sampleMap(roughness, uv0).x) * f.wet.smoothing(f.metalness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, f.death, highlight);
        s.roughness = f.frost.roughness(roughWet);
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = mul(f.frostNormal, f.tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((glow + emissive) + f.proximity * f.flashBoosted) + (actor::pvpTint() * rim2) * mat(PvPGlowIntensity)) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.albedo).w, uv, i);
        return s;
    }
};

/// `pet_opaque_skin`: the monster skin with the PvP tint after the blood, its rim
/// glowing in the emission before the flash.
public struct PetSkin<L : IMonsterLayout, O : IMonsterOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float mask = sampleMap(tex86, uvEm).x;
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

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float subsurface = sampleMap(tex145, uv.subsurface).x;
        actor::Frost frost = actor::Frost((actor::frostCoverFlat(vertexMask, objectPos, uv0.xy) * (1.0 - subsurface)) * actor::surfaceState().y);

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = O.color(blood.albedo(color), uv);
        float emissive = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                         blood.emissionScale();
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * actor::pvpTint();
        color = actor::pvpTinted(color, pvp);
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
        s.roughness = blood.roughness(sampleMap(roughness, uv0.xy).x) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         O.emission(((glow + emissive) + (actor::pvpTint() * rim2) * mat(PvPGlowIntensity)) +
                                        hit.emission(), uv)) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
