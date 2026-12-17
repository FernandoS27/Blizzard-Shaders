// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the monster graphs take before they part (the companions' too): the mapped and frosted
// normals, the frost, the hit flash, blood and the emissive inputs.

#include "prelude.slangh"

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

struct MonsterFrontPlainUvs
{
    [ForceInline] static float vertexMask(Interpolants i) { return i.texcoord11().z; }
};

public struct MonsterFrontPlain : IMonsterFront
{
    public static float vertexMask(Interpolants i) { return MonsterFrontPlainUvs.vertexMask(i); }
    public static float frost(float frost, MonsterUvs uv) { return actor::surfaceState().y * frost; }
    public static float mask(Interpolants i)
    {
        return sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? actor::PixelLayout.uv0(i).zw :
                         actor::PixelLayout.uv0(i).xy).x;
    }
};

MonsterOpaqueFront monsterOpaqueFront(Interpolants i, MonsterUvs uv) { return monsterFrontWith<MonsterFrontPlain>(i,
                                                                                                                  uv); }

MonsterOpaqueFront monsterFrontWith<F : IMonsterFront>(Interpolants i, MonsterUvs uv)
{
    MonsterOpaqueFront f = monsterFrontBare<F>(i, uv);
    f.blood = actor::Blood(actor::bloodMap, ObjectLayout.objectPos(i), mat(BloodinessBias), mat(BloodColor).w);
    float metalMap = sampleMap(metal, uv.maps.metal).x;
    f.metalness = metalMap - metalMap * f.blood.cover;
    return f;
}

/// The front without blood, for a program with no blood map: WGSL keeps a sample dxc drops.
MonsterOpaqueFront monsterFrontBare<F : IMonsterFront>(Interpolants i, MonsterUvs uv)
{
    MonsterOpaqueFront f;
    actor::Pixel px = actor::Pixel(i);
    float vertexMask = F.vertexMask(i);

    float2 baseRaw = sampleMap(normal, uv.maps.normal).xy * 2.0;
    float2 baseXy = baseRaw - 1.0;
    float baseZ = normalZ(baseXy);
    f.tbn = i.tangentFrame();
    f.viewNormal = mul(float3(baseXy, baseZ), f.tbn);

    f.viewDir = normalize(-px.viewPos);
    f.viewVec = normalize(f.viewDir);
    f.gDotV = dot(f.viewVec, normalize(px.geomNormal));

    // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
    float3 viewNormal = f.viewNormal;
    f.flash = actor::hitFlashFresnel(viewNormal, px.geomNormal, f.viewDir);
    float4 hitFlash = actor::hitFlash();
    float flashAmount = (hitFlash.w * powExp2(saturate(actor::hitFlashByMode(hitFlash.z, f.flash)), hitFlash.y)) *
                        hitFlash.x;
    f.flashBoosted = scene::daylight() * (flashAmount * (actor::hitFlashTintShape().z + 1.0) - flashAmount) +
                     flashAmount;
    f.tintWeight = powExp2(saturate(actor::hitFlashByMode(actor::hitFlashTintShape().y, f.flash)), hitFlash.y);
    f.flashColor = matOn(ColorHitflashEnabled) ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
    f.proximity = actor::hitProximity(px.viewPos, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));

    // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
    f.ao = sampleMap(ao, uv.maps.ao).x;
    f.frost = actor::Frost(F.frost(actor::frostCover(vertexMask, f.ao, px.objectPos, px.uv0.xy), uv));
    f.frostNormal = f.frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos);

    // Emission: the mask, the fresnel-weighted map and the colour.
    f.mask = F.mask(i);
    f.emMap = actor::emissiveMap(uv.maps.emissive, f.gDotV);
    f.emLerp = mat(EmissiveColorLerp) * f.mask + f.emMap;
    f.emColor = actor::emissiveColor(px.objectPos, uv.maps.emissiveColor, D4_MATTEX_EMISSIVE);

    f.blood = actor::Blood(0.0);
    f.metalness = sampleMap(metal, uv.maps.metal).x;
    f.wet = actor::Wetness(actor::WetResponse.Hero);
    f.height = actor::boundsHeight(px.objectPos);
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
