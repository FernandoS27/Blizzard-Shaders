// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' plain surface (`monster_opaque`, its alpha test, the mummy's flesh
// and the dissolve): one normal map bent by the frost, the vertex colour and the
// death darkening; the vertex fade on the second colour.

#include "prelude.slangh"

/// The skin emissive's hue and saturation shift, and the gloss's power.
static const float kMonsterHueShift = 0.045;
static const float kMonsterSaturationShift = 0.035;
static const float kMonsterGlossPower = 1.2;

/// The mummy's flesh: albedo and the emissive map trade places.
public struct MonsterLayoutMummy : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = MonsterLayoutOpaque.uvs(i);
        split(i.texcoord13(), u.maps.albedo, u.maps.emissive);
        return u;
    }
};

/// What the albedo and roughness maps make of the flesh.
public interface IMonsterFlesh
{
    static float3 albedo(float3 map, float rough);
    static float roughness(float rough, float3 map);
}

public struct MonsterFleshPlain : IMonsterFlesh
{
    public static float3 albedo(float3 map, float rough) { return map; }
    public static float roughness(float rough, float3 map) { return rough; }
};

/// The mummy's: the albedo darkened by the roughness map, its hue turned and paled;
/// rougher where the map is smooth and the flesh dark.
public struct MonsterFleshMummy : IMonsterFlesh
{
    public static float3 albedo(float3 map, float rough)
    {
        float3 hsv = rgbToHsv(map * rough);
        return hsvToRgb(float3(hsv.x + kMonsterHueShift, hsv.y - kMonsterSaturationShift, hsv.z));
    }
    public static float roughness(float rough, float3 map)
    {
        return powExp2((1.0 - rough) + rgbToHsv(map * rough).z, kMonsterGlossPower);
    }
};

/// `monster_opaque`: a skin colour laid over the albedo where the material says so,
/// blood, the hit flash, wetness and frost; darker once dead; the override colour
/// last, on the rim of the frosted normal, whose glow adds after the exposure.
public struct MonsterOpaque<L : IMonsterLayout, F : IMonsterFlesh> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        actor::Pixel px = actor::Pixel(i);

        float rough = sampleMap(roughness, px.uv0.xy).x;
        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        float3 base = F.albedo(albedoMap, rough);
        bool skin = matOn(SkinEmissive);
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, f.emColor, f.emLerp);
        color = f.blood.albedo(color);
        color = monsterFlashWet(f, color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float3 nvf = mul(f.frostNormal, f.tbn);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(nvf), f.height));
        float roughWet = f.blood.roughness(F.roughness(rough, albedoMap)) * f.wet.smoothing(f.metalness);
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = rim.over(actor::darkenAndHighlight(color, f.death, highlight));
        s.roughness = f.frost.roughness(roughWet);
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = actor::emitted(highlight, f.blood.emissionScale() *
                                    (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) + f.proximity * f.flashBoosted) +
                     rim.glow;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};

/// `monster_opaque_dissolve`: as the skin orders it, the override colour before the
/// flash on the rim of the unfrosted normal, its glow inside the exposure.
public struct MonsterOpaqueDissolve<L : IMonsterLayout, O : IMonsterOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i) { return MonsterDissolveSurface<L, O,
        MonsterFrontPlain>.evaluate(i); }
};

/// The dissolve's surface on the front @p F.
public struct MonsterDissolveSurface<L : IMonsterLayout, O : IMonsterOpacity, F : IMonsterFront> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterFrontWith<F>(i, uv);
        actor::Pixel px = actor::Pixel(i);

        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(f.viewNormal), f.height));
        float3 color = lerp(sampleMap(albedo, uv.maps.albedo).xyz, f.emColor, f.emLerp);
        color = f.blood.albedo(color);
        color = rim.over(color);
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
        s.emission = actor::emitted(highlight, (f.proximity * f.flashBoosted + rim.glow) +
                                    ((mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier)) *
                                    f.blood.emissionScale());
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.maps.albedo).w, uv, i);
        return s;
    }
};
