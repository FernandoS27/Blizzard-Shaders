// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' iridescent surface (`monster_opaque_iridescent` and its alpha test):
// the dissolve's surface with a ramp, read by the view's fresnel, laid over the albedo
// where a mask allows, and the metal taken away by that fresnel.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the emissive map and colour
/// in 14; the iridescence mask in 15.
public struct MonsterLayoutIridescent : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.ao = i.texcoord13().xy;
        u.normal = i.texcoord13().zw;
        u.emissive = i.texcoord14().xy;
        u.emissiveColor = i.texcoord14().zw;
        float4 objectPos = i.texcoord7();
        u.dissolveNoise = actor::boundsCylinderUv(objectPos);
        u.dissolveSwipe = u.dissolveNoise;
        return u;
    }
};

public struct MonsterIridescent<L : IMonsterLayout, O : IMonsterOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = L.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        float2 uv0 = i.texcoord8().xy;

        // The ramp's coordinate: the view on the unnormalised geometric normal.
        float irid = saturate(powExp2(dot(f.viewDir, i.viewNormal()), mat(FresnelPower)));
        float metalMap = sampleMap(metal, uv.metal).x * (1.0 - irid);
        f.metalness = metalMap - metalMap * f.blood.cover;

        float glow = actor::rimGlow(normalize(f.viewNormal), f.height);
        float4 over = actor::overrideColor();
        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, f.emColor, f.emLerp);
        float irMask = saturate((mat(IridescentStrenght) * irid) * sampleMap(tex108, i.texcoord15().xy).x);
        color = lerp(color, sampleMapWith(tex11, rampSampler, float2(irid, 0.125)).xyz, irMask);
        color = f.blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        // The flash and the vertex colour; no wet darkening.
        float3 tinted = saturate((actor::hitFlashTint() - 1.0) * f.tintWeight + 1.0) * color;
        color = f.proximity * ((tinted - color) + (f.flashColor - tinted) * saturate(f.flashBoosted)) + color;
        color = actor::vertexColorTinted(color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float roughWet = f.blood.roughness(sampleMap(roughness, uv0).x) *
                         f.wet.answering(actor::WetResponse.Item).smoothing(f.metalness);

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
