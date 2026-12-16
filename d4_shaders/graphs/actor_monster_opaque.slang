// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' plain surface (`monster_opaque`, its alpha test, the mummy's flesh
// and the dissolve): one normal map bent by the frost, the vertex colour and the
// death darkening; the vertex fade on the second colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the normal and the
/// emissive colour in 14; the dissolve wraps around the bounds.
public struct MonsterLayoutOpaque : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.ao = i.texcoord12().zw;
        u.emissive = i.texcoord13().xy;
        u.albedo = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.emissiveColor = i.texcoord14().zw;
        float4 objectPos = i.texcoord7();
        u.dissolveNoise = actor::boundsCylinderUv(objectPos);
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

/// The mummy's flesh: albedo and the emissive map trade places.
public struct MonsterLayoutMummy : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = MonsterLayoutOpaque.uvs(i);
        u.albedo = i.texcoord13().xy;
        u.emissive = i.texcoord13().zw;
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
        return hsvToRgb(float3(hsv.x + 0.0450000018, hsv.y - 0.0350000001, hsv.z));
    }
    public static float roughness(float rough, float3 map)
    {
        return powExp2((1.0 - rough) + rgbToHsv(map * rough).z, 1.20000005);
    }
};

/// What both monster graphs take before they part: the mapped and frosted normals,
/// the frost, the hit flash, blood and the emissive inputs.
struct MonsterOpaqueFront
{
    float3 viewNormal, frostNormal, viewDir, viewVec, emColor, flashColor;
    float3x3 tbn;
    float ao, flash, flashBoosted, tintWeight, mask, emMap, emLerp;
    float metalness, gDotV, proximity, height, death;
    actor::Frost frost;
    actor::Blood blood;
    actor::Wetness wet;
};

/// Where the fronts part: the vertex mask, the frost's last factors and the emissive mask.
public interface IMonsterFront
{
    static float vertexMask(Interpolants i);
    static float frost(float frost, MonsterUvs uv);
    static float mask(Interpolants i);
}

public struct MonsterFrontPlain : IMonsterFront
{
    public static float vertexMask(Interpolants i) { return i.texcoord11().z; }
    public static float frost(float frost, MonsterUvs uv) { return actor::surfaceState().y * frost; }
    public static float mask(Interpolants i)
    {
        return sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord9().xy : i.texcoord8().xy).x;
    }
};

MonsterOpaqueFront monsterOpaqueFront(Interpolants i, MonsterUvs uv) { return monsterFrontWith<MonsterFrontPlain>(i, uv); }

MonsterOpaqueFront monsterFrontWith<F : IMonsterFront>(Interpolants i, MonsterUvs uv)
{
    MonsterOpaqueFront f = monsterFrontBare<F>(i, uv);
    f.blood = actor::Blood(tex159, i.texcoord7(), mat(BloodinessBias), mat(BloodColor).w);
    float metalMap = sampleMap(metal, uv.metal).x;
    f.metalness = metalMap - metalMap * f.blood.cover;
    return f;
}

/// The front without blood, for a program with no blood map: WGSL keeps a sample dxc drops.
MonsterOpaqueFront monsterFrontBare<F : IMonsterFront>(Interpolants i, MonsterUvs uv)
{
    MonsterOpaqueFront f;
    float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
    float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
    float vertexMask = F.vertexMask(i);

    float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
    float2 baseXy = baseRaw - 1.0;
    float baseZ = normalZ(baseXy);
    f.tbn = i.tangentFrame();
    f.viewNormal = mul(float3(baseXy, baseZ), f.tbn);

    f.viewDir = normalize(-viewPos);
    f.viewVec = normalize(f.viewDir);
    f.gDotV = dot(f.viewVec, normalize(geomNormal));

    // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
    float3 viewNormal = f.viewNormal;
    f.flash = actor::hitFlashFresnel(viewNormal, geomNormal, f.viewDir);
    float4 hitFlash = actor::hitFlash();
    float flashAmount = (hitFlash.w * powExp2(saturate(actor::hitFlashByMode(hitFlash.z, f.flash)), hitFlash.y)) * hitFlash.x;
    f.flashBoosted = scene::wetness().x * (flashAmount * (actor::hitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
    f.tintWeight = powExp2(saturate(actor::hitFlashByMode(actor::hitFlashTintShape().y, f.flash)), hitFlash.y);
    f.flashColor = mat(ColorHitflashEnabled) > 0.5 ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
    f.proximity = actor::hitProximity(viewPos, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));

    // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
    f.ao = sampleMap(ao, uv.ao).x;
    f.frost = actor::Frost(F.frost(actor::frostCover(vertexMask, f.ao, objectPos, uv0.xy), uv));
    f.frostNormal = f.frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos);

    // Emission: the mask, the fresnel-weighted map and the colour.
    f.mask = F.mask(i);
    f.emMap = actor::emissiveMap(uv.emissive, f.gDotV);
    f.emLerp = mat(EmissiveColorLerp) * f.mask + f.emMap;
    f.emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

    f.blood = actor::Blood(0.0);
    f.metalness = sampleMap(metal, uv.metal).x;
    f.wet = actor::Wetness(actor::WetResponse.Hero);
    f.height = actor::boundsHeight(objectPos);
    f.death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
    return f;
}

/// The flash over a colour, then the vertex colour and the wet darkening.
float3 monsterFlashWet(MonsterOpaqueFront front, float3 color, Interpolants i)
{
    float3 tinted = saturate((actor::hitFlashTint() - 1.0) * front.tintWeight + 1.0) * color;
    color = front.proximity * ((tinted - color) + (front.flashColor - tinted) * saturate(front.flashBoosted)) + color;
    color = actor::vertexColorTinted(color, i);
    return color * front.wet.darkening(front.metalness);
}

/// `monster_opaque`: a skin colour laid over the albedo where the material says so,
/// blood, the hit flash, wetness and frost; darker once dead; the override colour
/// last, on the rim of the frosted normal, whose glow adds after the exposure.
public struct MonsterOpaque<L : IMonsterLayout, F : IMonsterFlesh> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        float2 uv0 = i.texcoord8().xy;

        float rough = sampleMap(roughness, uv0).x;
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        float3 base = F.albedo(albedoMap, rough);
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, f.emColor, f.emLerp);
        color = f.blood.albedo(color);
        color = monsterFlashWet(f, color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float3 nvf = mul(f.frostNormal, f.tbn);
        float glow = actor::rimGlow(normalize(nvf), f.height);
        float4 over = actor::overrideColor();
        float roughWet = f.blood.roughness(F.roughness(rough, albedoMap)) * f.wet.smoothing(f.metalness);
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = lerp(actor::darkenAndHighlight(color, f.death, highlight), over.xyz, over.w * glow);
        s.roughness = f.frost.roughness(roughWet);
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         f.blood.emissionScale() * (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) +
                             f.proximity * f.flashBoosted) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};

/// `monster_opaque_dissolve`: as the skin orders it, the override colour before the
/// flash on the rim of the unfrosted normal, its glow inside the exposure.
public struct MonsterOpaqueDissolve<L : IMonsterLayout, O : IMonsterOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i) { return MonsterDissolveSurface<L, O, MonsterFrontPlain>.evaluate(i); }
};

/// The dissolve's surface on the front @p F.
public struct MonsterDissolveSurface<L : IMonsterLayout, O : IMonsterOpacity, F : IMonsterFront> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterFrontWith<F>(i, uv);
        float2 uv0 = i.texcoord8().xy;

        float glow = actor::rimGlow(normalize(f.viewNormal), f.height);
        float4 over = actor::overrideColor();
        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, f.emColor, f.emLerp);
        color = f.blood.albedo(color);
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
                         (f.proximity * f.flashBoosted + glow) +
                             ((mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier)) *
                                 f.blood.emissionScale()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.albedo).w, uv, i);
        return s;
    }
};
