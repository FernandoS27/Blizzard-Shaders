// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow (`hero_opaque_hollow`, `hollow_monster_opaque` and their alpha tests): a
// second layer of maps swiped in over the hero's or the monster's surface by a
// distorted mask, the base maps pushed by the same distortion where the mask is.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex rows of the transforms (the translator's): the layer's UV, then its
// albedo, normal, roughness, metal and emissive mask maps; the emissive colour map's.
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

// The swipe's mask (221) and the layer's metal (117); its albedo, normal and roughness
// are 13, 48 and 113, its emissive mask 202, the distortion 105.
#ifdef D4_VK_BINDINGS
#define D4_HOLLOW_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_HOLLOW_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex117
#define D4_T_tex117 t0
#endif
#ifndef D4_T_tex221
#define D4_T_tex221 t0
#endif
D4_HOLLOW_ROLE(117)
D4_HOLLOW_ROLE(221)

namespace diablo4::actor
{
/// The hollow layer at a pixel.
public struct HollowLayer
{
    /// The layer's UV, before each of its maps' own transform.
    public float2 uv;
    public float4 albedo;
    /// How much of the layer shows: the swiped mask times the albedo's alpha.
    public float amount;
    /// The offset the base maps take where the undistorted mask swipes.
    public float2 offset;
};

/// The distortion map (at @p distortionUv) pushes the mask's, the layer's and the base
/// maps' UVs, each by its own strength; @p layerRow and @p albedoRow are the CBMatTex
/// rows of the layer's UV and its albedo.
public HollowLayer hollow(float2 uv0, float2 distortionUv, uint layerRow, uint albedoRow)
{
    float2 distortion = (sampleMapWith(tex105, uvNoiseSampler, distortionUv).xy * 2.0 - 1.0) *
                        float2(mat(UVDistortionGlobalUStrengthHollow), mat(UVDistortionGlobalVStrengthHollow)) *
                        mat(UVDistortionGlobalStrengthHollow);
    float bias = mat(HollowMask) * 2.0 - 1.0;
    float maskStrength = mat(UVDistortionHollowMask), layerStrength = mat(UVDistortionHollowLayer);
    HollowLayer hollow;
    hollow.uv = matTexTransform(layerRow, mad(distortion, float2(layerStrength, layerStrength), uv0));
    hollow.albedo = sampleMap(tex13, matTexTransform(albedoRow, hollow.uv));
    hollow.amount = hollowSwipe(saturate(bias + sampleMap(tex221, mad(float2(maskStrength, maskStrength), distortion, uv0)).x)) *
                    hollow.albedo.w;
    hollow.offset = (distortion * mat(UVDistortionBaseLayerHollow)) * hollowSwipe(saturate(bias + sampleMap(tex221, uv0).x));
    return hollow;
}
} // namespace diablo4::actor

/// The swipe's falloff: smoothstep between the falloff's ends.
float hollowSwipe(float mask)
{
    float swipe = saturate((mask - mat(HollowMaskSwipeFalloffMin)) /
                           (mat(HollowMaskSwipeFalloffMax) - mat(HollowMaskSwipeFalloffMin)));
    return saturate(smoothCurve(swipe));
}

/// The hero surface with the hollow layer's albedo, normal, roughness, metal and
/// emissive mask over its own.
public struct HeroHollow<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 uvC = i.texcoord19(), uvD = i.texcoord20();
        float2 uvDye = i.texcoord21().xy;
        float vertexMask = i.texcoord10().z;

        actor::HollowLayer hollow = actor::hollow(uv0, i.texcoord15().xy, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float amount = hollow.amount;
        float2 uvBase = hollow.offset + i.texcoord12().xy, uvBase0 = hollow.offset + uv0;

        actor::DetailSets sets = actor::DetailSets(uvDye, uvC.xy, uvC.zw, uvD.zw);

        // Normal: the layer's over the base where it shows, then each detail set's.
        float3 baseN = lerp(unpackNormal(sampleMap(normal, uvBase).xy),
                            unpackNormal(sampleMap(tex48, matTexTransform(D4_MATTEX_HOLLOW_NORMAL, hollow.uv)).xy), amount);
        float3 n = sets.laidStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvBase).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0));

        // The dye, over the layered albedo and roughness.
        float4 albedoBase = sampleMap(albedo, hollow.offset + i.texcoord11().zw);
        float3 albedoMap = lerp(albedoBase.xyz, hollow.albedo.xyz, amount);
        actor::Dye dye = actor::Dye(uv0, sets.mask, albedoMap,
                          lerp(sampleMap(roughness, uvBase0).x,
                               sampleMap(tex113, matTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, hollow.uv)).x, amount));

        // Emission: the layered mask (optionally sharpened), the fresnel-weighted map and the colour.
        float emMask = lerp(sampleMap(tex86, uvBase0).x,
                            sampleMap(tex202, matTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, hollow.uv)).x, amount);
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emMask);
        float emMap = actor::emissiveMap(i.texcoord14().zw, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord16().xy, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5
                             ? dye.tex.z
                             : lerp(sampleMap(metal, hollow.offset + i.texcoord11().xy).x,
                                    sampleMap(tex117, matTexTransform(D4_MATTEX_HOLLOW_METAL, hollow.uv)).x, amount);
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);
        float4 over = actor::overrideColor();

        actor::Surface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                             blood.emissionScale() +
                         hit.emission()) / readExposure(tex151, exposureSampler) + glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(albedoBase.w, actor::boundsAngle(objectPos), i);
        return s;
    }
};

/// `hollow_monster_opaque`: the monster's surface under the hollow layer, ordered as the
/// dissolve's (the override colour before the flash, on the rim of the unfrosted
/// normal, its glow inside the exposure) and frosted as the hero's.
public struct HollowMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;

        actor::HollowLayer hollow = actor::hollow(uv0, i.texcoord15().xy, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float amount = hollow.amount;
        float2 uvBase = hollow.offset + i.texcoord12().zw, uvBase0 = hollow.offset + uv0;

        // Normal: the layer's over the base where it shows.
        float3 n = lerp(unpackNormal(sampleMap(normal, uvBase).xy),
                        unpackNormal(sampleMap(tex48, matTexTransform(D4_MATTEX_HOLLOW_NORMAL, hollow.uv)).xy), amount);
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
        float3 nFrosted = frost.normal(n, objectPos);

        // Emission: the layered mask, the fresnel-weighted map and the colour.
        float mask = lerp(sampleMap(tex86, uvBase0).x,
                          sampleMap(tex202, matTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, hollow.uv)).x, amount);
        float emMap = actor::emissiveMap(i.texcoord14().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, i.texcoord16().xy, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = lerp(sampleMap(metal, hollow.offset + i.texcoord11().xy).x,
                              sampleMap(tex117, matTexTransform(D4_MATTEX_HOLLOW_METAL, hollow.uv)).x, amount);
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();

        // Albedo: the layered map, the skin colour where the material says so, toward the
        // emissive colour, then blood, the override colour, the flash, wetness and frost.
        float4 albedoBase = sampleMap(albedo, hollow.offset + i.texcoord11().zw);
        float3 base = lerp(albedoBase.xyz, hollow.albedo.xyz, amount);
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        color = frost.albedo(color * wet.darkening(metalness));
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float rough = lerp(sampleMap(roughness, uvBase0).x,
                           sampleMap(tex113, matTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, hollow.uv)).x, amount);
        float roughWet = blood.roughness(rough) * wet.smoothing(metalness);
        float emTerm = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             blood.emissionScale() *
                                 (skin ? mat(EmissiveMin) * (1.0 - emTerm) + emTerm : emTerm)) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoBase.w;
        return s;
    }
};
