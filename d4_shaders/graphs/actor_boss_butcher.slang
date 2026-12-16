// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `boss_butcher_opaque_alphatest`: the plain monster (graphs/actor_monster_opaque.slang)
// with its own blood: two scrolls of a blood map around the bounds, raised by a power
// of the bloodiness, darken the albedo toward red. Its emissive mask is two maps, added
// or multiplied by the blend mode; no skin colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

public struct BossButcher : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;

        float2 baseRaw = sampleMap(normal, i.texcoord12().zw).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = sampleMap(ao, i.texcoord12().xy).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos);

        // Blood: the map scrolled down and up around the bounds, the bloodiness (or the
        // material's override) to a power lifting it.
        float angle = actor::boundsAngle(objectPos), down = 1.0 - actor::boundsAt(objectPos, 2);
        float scroll = scene::time() * 0.00499999989;
        float bloodMap = sampleMap(tex12, float2(angle * 0.75, (down + scroll) * 0.75)).x *
                         sampleMap(tex12, float2(angle * 3.0, (down - scroll) * 3.0)).x;
        float bloodiness = mat(BloodinessOverride) >= 0.0 ? mat(BloodinessOverride) : actor::bloodiness();
        float lift = powExp2(bloodiness, mat(BloodinessPower)) - 1.0;
        float raised = saturate(saturate(bloodMap * mat(BloodinessMultiplier)) + lift) - lift;
        actor::Blood blood = actor::Blood(saturate(raised > -lift ? raised * actor::kBloodBoost : 0.0));

        // Emission: two masks, the fresnel-weighted map and the colour.
        float mask1 = mat(EmissiveMultiplier) * sampleMap(tex86, i.texcoord13().xy).x;
        float mask2 = sampleMap(tex202, i.texcoord14().xy).x * mat(EmissiveMultiplier2);
        float mask = mat(EmissiveBlendMode) == MaskBlend.Multiply ? mask1 * mask2 : mask1 + mask2;
        float emMap = actor::emissiveMap(i.texcoord13().zw, gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(objectPos)
                                                            : i.texcoord14().zw;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? sampleMap(tex11, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float metalMap = sampleMap(metal, i.texcoord11().xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        // Albedo: toward the emissive colour, then the blood's red, the flash, the vertex
        // colour, wetness and frost.
        float4 albedoMap = sampleMap(albedo, i.texcoord11().zw);
        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = float3(lerp(color.x, actor::kBloodRed, blood.cover), color.y - blood.cover * color.y, color.z - blood.cover * color.z);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        color = frost.albedo(color * wet.darkening(metalness));
        float3 highlight = actor::highlight(gDotV);
        float3 frostViewNormal = mul(frostNormal, tbn);
        float glow = actor::rimGlow(normalize(frostViewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();
        float roughWet = blood.roughness(sampleMap(roughness, uv0).x) * wet.smoothing(metalness);
        float em = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = lerp(actor::darkenAndHighlight(color, death, highlight), over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = frostViewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), em + hit.emission()) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
