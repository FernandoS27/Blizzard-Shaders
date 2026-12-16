// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `hollow_monster_opaque_pbr_vertAnim_noise_directional`: the hollow monster
// (graphs/actor_hero_hollow.slang) drawn with the noise vertex animation. Its
// interpolants from TEXCOORD10 on sit one register up, and it has no override colour
// or rim glow.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_HOLLOW_LAYER
#define D4_MATTEX_HOLLOW_LAYER 0
#endif
#ifndef D4_MATTEX_HOLLOW_ALBEDO
#define D4_MATTEX_HOLLOW_ALBEDO 0
#endif
#ifndef D4_MATTEX_HOLLOW_NORMAL
#define D4_MATTEX_HOLLOW_NORMAL 0
#endif
#ifndef D4_MATTEX_HOLLOW_ROUGHNESS
#define D4_MATTEX_HOLLOW_ROUGHNESS 0
#endif
#ifndef D4_MATTEX_HOLLOW_METAL
#define D4_MATTEX_HOLLOW_METAL 0
#endif
#ifndef D4_MATTEX_HOLLOW_EMISSIVE
#define D4_MATTEX_HOLLOW_EMISSIVE 0
#endif
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

public struct HollowMonsterNoise : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord11().z;

        actor::HollowLayer h = actor::hollow(uv0, i.texcoord16().xy, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float m = h.amount;
        float2 uvBase = h.offset + i.texcoord13().zw, uvBase0 = h.offset + uv0;

        // Normal: the layer's over the base where it shows.
        float3 n = lerp(unpackNormal(sampleMap(normal, uvBase).xy),
                        unpackNormal(sampleMap(tex48, matTexTransform(D4_MATTEX_HOLLOW_NORMAL, h.uv)).xy), m);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvBase).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0));
        float3 frostNormal = frost.normal(n, objectPos);

        // Emission: the layered mask, the fresnel-weighted map and the colour.
        float mask = lerp(sampleMap(tex86, uvBase0).x, sampleMap(tex202, matTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, h.uv)).x, m);
        float emMap = actor::emissiveMap(i.texcoord15().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord17().xy, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = lerp(sampleMap(metal, h.offset + i.texcoord12().xy).x,
                              sampleMap(tex117, matTexTransform(D4_MATTEX_HOLLOW_METAL, h.uv)).x, m);
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);

        // Albedo: the layered map, the skin colour where the material says so, toward the
        // emissive colour, then blood, the flash, wetness and frost.
        float4 albedoBase = sampleMap(albedo, h.offset + i.texcoord12().zw);
        float3 base = lerp(albedoBase.xyz, h.albedo.xyz, m);
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, emColor, emLerp);
        color = blood.albedo(color);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        color = frost.albedo(color * wet.darkening(metalness));
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float rough = lerp(sampleMap(roughness, uvBase0).x,
                           sampleMap(tex113, matTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, h.uv)).x, m);
        float roughWet = blood.roughness(rough) * wet.smoothing(metalness);
        float em = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frostNormal, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         blood.emissionScale() * (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) +
                             hit.emission()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoBase.w;
        return s;
    }
};
