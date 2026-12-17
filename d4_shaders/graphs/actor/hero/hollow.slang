// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow (`hero_opaque_hollow`, `hollow_monster_opaque` and their alpha tests): a
// second layer of maps swiped in over the hero's or the monster's surface by a
// distorted mask, the base maps pushed by the same distortion where the mask is.

#include "prelude.slangh"
namespace diablo4::actor
{

} // namespace diablo4::actor

struct HeroHollowUvs
{
    float vertexMask;
    float2 metal, albedo, base, emissive, distortion, emissiveColor, detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), metal, albedo);
        base = i.texcoord12().xy;
        emissive = i.texcoord14().zw;
        distortion = i.texcoord15().xy;
        emissiveColor = i.texcoord16().xy;
        split(i.texcoord19(), detail1, detail2);
        detail3 = i.texcoord20().zw;
        dyeMask = i.texcoord21().xy;
    }
};

/// The hero surface with the hollow layer's albedo, normal, roughness, metal and
/// emissive mask over its own.
public struct HeroHollow<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroHollowUvs uv = HeroHollowUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float2 uvDye = uv.dyeMask;
        float vertexMask = uv.vertexMask;

        actor::HollowLayer hollow = actor::hollow(px.uv0.xy, uv.distortion, D4_MATTEX_HOLLOW_LAYER,
                                                  D4_MATTEX_HOLLOW_ALBEDO);
        float amount = hollow.amount;
        float2 uvBase = hollow.offset + uv.base, uvBase0 = hollow.offset + px.uv0.xy;

        actor::DetailSets sets = actor::DetailSets(uvDye, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the layer's over the base where it shows, then each detail set's.
        float3 baseN = lerp(unpackNormal(sampleMap(normal, uvBase).xy),
                            unpackNormal(sampleMap(actor::hollowNormalMap, matTexTransform(D4_MATTEX_HOLLOW_NORMAL, hollow.uv)).xy), amount);
        float3 n = sets.laidStepwise(baseN);

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uvBase).x;
        float nDotV = dot(px.viewVec, normalize(viewNormal));

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        // The dye, over the layered albedo and roughness.
        float4 albedoBase = sampleMap(albedo, hollow.offset + uv.albedo);
        float3 albedoMap = lerp(albedoBase.xyz, hollow.albedo.xyz, amount);
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap,
                                    lerp(sampleMap(roughness, uvBase0).x,
                                         sampleMap(actor::hollowRoughnessMap, matTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, hollow.uv)).x,
                                         amount));

        // Emission: the layered mask (optionally sharpened), the fresnel-weighted map and the colour.
        float emMask = lerp(sampleMap(emissiveMaskMap, uvBase0).x,
                            sampleMap(actor::hollowEmissiveMap, matTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, hollow.uv)).x, amount);
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emMask);
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) * mat(FresnelStrength)) *
                           roughDetail;
        float3 color = em.over(base);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = matOn(UsesDyeOpacityPackedTexture)
                             ? dye.tex.z
                             : lerp(sampleMap(metal, hollow.offset + uv.metal).x,
                                    sampleMap(actor::hollowMetalMap, matTexTransform(D4_MATTEX_HOLLOW_METAL, hollow.uv)).x, amount);
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(px.objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        actor::Rim rim = actor::Rim(actor::rimGlow(nvFrostedUnit, height));
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.albedo = rim.over(lit);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight, em.term() * blood.emissionScale() + hit.emission()) + rim.glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(albedoBase.w, actor::boundsAngle(px.objectPos), i);
        return s;
    }
};

struct HollowMonsterUvs
{
    float vertexMask;
    float2 metal, albedo, base, emissive, distortion, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), metal, albedo);
        base = i.texcoord12().zw;
        emissive = i.texcoord14().zw;
        distortion = i.texcoord15().xy;
        emissiveColor = i.texcoord16().xy;
    }
};

/// `hollow_monster_opaque`: the monster's surface under the hollow layer, ordered as the
/// dissolve's (the override colour before the flash, on the rim of the unfrosted
/// normal, its glow inside the exposure) and frosted as the hero's.
public struct HollowMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HollowMonsterUvs uv = HollowMonsterUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        actor::HollowLayer hollow = actor::hollow(px.uv0.xy, uv.distortion, D4_MATTEX_HOLLOW_LAYER,
                                                  D4_MATTEX_HOLLOW_ALBEDO);
        float amount = hollow.amount;
        float2 uvBase = hollow.offset + uv.base, uvBase0 = hollow.offset + px.uv0.xy;

        // Normal: the layer's over the base where it shows.
        float3 n = lerp(unpackNormal(sampleMap(normal, uvBase).xy),
                        unpackNormal(sampleMap(actor::hollowNormalMap, matTexTransform(D4_MATTEX_HOLLOW_NORMAL, hollow.uv)).xy), amount);
        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uvBase).x;

        actor::HitFlash hit = px.hit(viewNormal);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrosted = frost.normal(n, px.objectPos);

        // Emission: the layered mask, the fresnel-weighted map and the colour.
        float mask = lerp(sampleMap(emissiveMaskMap, uvBase0).x,
                          sampleMap(actor::hollowEmissiveMap, matTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, hollow.uv)).x, amount);
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        actor::Blood blood = px.blood();
        float metalMap = lerp(sampleMap(metal, hollow.offset + uv.metal).x,
                              sampleMap(actor::hollowMetalMap, matTexTransform(D4_MATTEX_HOLLOW_METAL, hollow.uv)).x, amount);
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        // Albedo: the layered map, the skin colour where the material says so, toward the
        // emissive colour, then blood, the override colour, the flash, wetness and frost.
        float4 albedoBase = sampleMap(albedo, hollow.offset + uv.albedo);
        float3 base = lerp(albedoBase.xyz, hollow.albedo.xyz, amount);
        bool skin = matOn(SkinEmissive);
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = em.over(base);
        color = blood.albedo(color);
        color = rim.over(color);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        color = frost.albedo(color * wet.darkening(metalness));
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float rough = lerp(sampleMap(roughness, uvBase0).x,
                           sampleMap(actor::hollowRoughnessMap, matTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, hollow.uv)).x, amount);
        float roughWet = blood.roughness(rough) * wet.smoothing(metalness);
        float emTerm = em.term();

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, px.tbn);
        s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) + blood.emissionScale() *
                                    (skin ? mat(EmissiveMin) * (1.0 - emTerm) + emTerm : emTerm));
        s.visible = fadeKept(i);
        s.alpha = albedoBase.w;
        return s;
    }
};
