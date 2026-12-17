// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The pets' surfaces (`pet_opaque`, its alpha test and motion blur): the dissolving
// monster's order, with a hostile player's tint.

#include "prelude.slangh"

/// The necro glow: its source's height, the throb's rate, swing (0.15 folded) and base, the
/// facing's floor, the throb's reach, gain, power and strength, the highlight's gain and
/// base, and the light's green.
static const float kPetGlowHeight = 1.5;
static const float kPetThrobRate = 3.0;
static const float kPetThrobSwing = asfloat(0x3E19999Cu);
static const float kPetThrobBase = 0.9;
static const float kPetFacingScale = 0.95;
static const float kPetFacingFloor = 0.05;
static const float kPetThrobReach = 0.8;
static const float kPetThrobGain = 1.25;
static const float kPetThrobPower = 4.0;
static const float kPetThrobStrength = 1.5;
static const float kPetHighlightGain = 4.0;
static const float kPetHighlightBase = 0.7;
static const float kPetLightGreen = 1.593834;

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

/// The interpolants this file's graphs read, by the map or value each feeds.
struct PetUvs
{
    [ForceInline] static float3 glowDirection(Interpolants i) { return i.texcoord11().xyz; }
    [ForceInline] static float vertexMask(Interpolants i) { return i.texcoord11().z; }
};

/// The necromancer's skeleton: a throbbing light 1.5 up the object's axis, on the faces
/// that look at it, brighter at grazing angles and tinting the colour blue-green.
public struct PetGlowNecro : IPetGlow
{
    static float light(Interpolants i)
    {
        float3 obj = ObjectLayout.objectPos(i).xyz;
        float dz = obj.z - kPetGlowHeight;
        float dist = sqrt((obj.y * obj.y + obj.x * obj.x) + dz * dz);
        float throb = (clamp(sin(scene::time() * kPetThrobRate), -1.0, 1.0) + 1.0) * kPetThrobSwing + kPetThrobBase;
        float facing =
            clamp(powExp2(max(dot(normalize(float3(-obj.x, -obj.y, kPetGlowHeight - obj.z)), PetUvs.glowDirection(i)), 0.0),
                          0.5),
                             0.0, 1.0) * kPetFacingScale + kPetFacingFloor;
        return (powExp2(throb * max((kPetThrobReach - dist) * kPetThrobGain, 0.0), kPetThrobPower) *
                kPetThrobStrength) * facing;
    }
    public static float emissive(float emissive, float gDotV, Interpolants i)
    {
        float hl = 1.0 - gDotV;
        return ((hl * hl) * kPetHighlightGain + kPetHighlightBase) * light(i) + emissive;
    }
    public static float3 blood(float3 color, actor::Blood blood, Interpolants i)
    {
        float l = light(i);
        float3 d = (mat(BloodColor).xyz - color) * blood.cover;
        return float3(d.x + color.x, (color.y + l * kPetLightGreen) + d.y, (color.z + l * 2.0) + d.z);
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
        actor::Pixel px = actor::Pixel(i);

        float emissive = N.emissive(((mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier)) *
                                        f.blood.emissionScale(),
                                    f.gDotV, i);
        float rim = 1.0 - abs(f.gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * actor::pvpTint();
        float glow = actor::rimGlow(normalize(f.viewNormal), f.height);
        float4 over = actor::overrideColor();
        float3 color = lerp(sampleMap(albedo, uv.maps.albedo).xyz, f.emColor, f.emLerp);
        color = N.blood(color, f.blood, i);
        color = actor::pvpTinted(color, pvp);
        color = lerp(color, over.xyz, over.w * glow);
        color = monsterFlashWet(f, color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float roughWet = f.blood.roughness(sampleMap(roughness, px.uv0.xy).x) * f.wet.smoothing(f.metalness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, f.death, highlight);
        s.roughness = f.frost.roughness(roughWet);
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = mul(f.frostNormal, f.tbn);
        s.emission = actor::emitted(highlight, ((glow + emissive) + f.proximity * f.flashBoosted) +
                                    (actor::pvpTint() * rim2) * mat(PvPGlowIntensity));
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.maps.albedo).w, uv, i);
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
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = PetUvs.vertexMask(i);

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float mask = sampleMap(emissiveMaskMap, uvEm).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float height = actor::boundsHeight(px.objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float subsurface = sampleMap(subsurfaceMaskMap, uv.subsurface).x;
        actor::Frost frost =
            actor::Frost((actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) * (1.0 - subsurface)) *
                         actor::surfaceState().y);

        float3 color = em.over(sampleMap(albedo, uv.maps.albedo).xyz);
        color = O.color(blood.albedo(color), uv);
        float emissive = em.term() * blood.emissionScale();
        float rim = 1.0 - abs(px.gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * actor::pvpTint();
        color = actor::pvpTinted(color, pvp);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        // Dead: darker over the darkening's duration, unless held off.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(sampleMap(roughness, px.uv0.xy).x) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight,
                                    O.emission(((glow + emissive) + (actor::pvpTint() * rim2) * mat(PvPGlowIntensity)) +
                                               hit.emission(), uv));
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.maps.albedo).w, uv, i);
        return s;
    }
};
