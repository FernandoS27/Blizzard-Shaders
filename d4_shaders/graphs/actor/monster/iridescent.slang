// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' iridescent surface (`monster_opaque_iridescent` and its alpha test):
// the dissolve's surface with a ramp, read by the view's fresnel, laid over the albedo
// where a mask allows, and the metal taken away by that fresnel.

#include "prelude.slangh"

/// The iridescence ramp's row.
static const float kIridescentRampRow = 0.125;

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the emissive map and colour
/// in 14; the iridescence mask in 15.
public struct MonsterLayoutIridescent : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.albedo);
        split(i.texcoord13(), u.maps.ao, u.maps.normal);
        split(i.texcoord14(), u.maps.emissive, u.maps.emissiveColor);
        float4 objectPos = i.texcoord7();
        u.dissolveNoise = actor::boundsCylinderUv(objectPos);
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

struct MonsterIridescentUvs
{
    float2 iridescenceMask;
    [ForceInline] __init(Interpolants i) { iridescenceMask = i.texcoord15().xy; }
};

public struct MonsterIridescent<L : IMonsterLayout, O : IMonsterOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterIridescentUvs uvs = MonsterIridescentUvs(i);
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        actor::Pixel px = actor::Pixel(i);

        // The ramp's coordinate: the view on the unnormalised geometric normal.
        float irid = saturate(powExp2(dot(f.viewDir, i.viewNormal()), mat(FresnelPower)));
        float metalMap = sampleMap(metal, uv.maps.metal).x * (1.0 - irid);
        f.metalness = metalMap - metalMap * f.blood.cover;

        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(f.viewNormal), f.height));
        float3 color = lerp(sampleMap(albedo, uv.maps.albedo).xyz, f.emColor, f.emLerp);
        float irMask = saturate((mat(IridescentStrenght) * irid) *
                                sampleMap(actor::iridescenceMaskMap, uvs.iridescenceMask).x);
        color = lerp(color, sampleMapWith(actor::iridescenceRampMap, rampSampler, float2(irid, kIridescentRampRow)).xyz,
                     irMask);
        color = f.blood.albedo(color);
        color = rim.over(color);
        // The flash and the vertex colour; no wet darkening.
        float3 tinted = saturate((actor::hitFlashTint() - 1.0) * f.tintWeight + 1.0) * color;
        color = f.proximity * ((tinted - color) + (f.flashColor - tinted) * saturate(f.flashBoosted)) + color;
        color = actor::vertexColorTinted(color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float roughWet = f.blood.roughness(sampleMap(roughness, px.uv0.xy).x) *
                         f.wet.answering(actor::WetResponse.Item).smoothing(f.metalness);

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
