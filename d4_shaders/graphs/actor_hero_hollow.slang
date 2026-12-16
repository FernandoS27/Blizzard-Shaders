// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow (`hero_opaque_hollow`, `hollow_monster_opaque` and their alpha tests): a
// second layer of maps swiped in over the hero's or the monster's surface by a
// distorted mask, the base maps pushed by the same distortion where the mask is.

implementing d4_shaders;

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

/// The hollow layer at a pixel.
public struct D4HollowLayer
{
    /// The layer's UV, before each of its maps' own transform.
    public float2 uv;
    public float4 albedo;
    /// How much of the layer shows: the swiped mask times the albedo's alpha.
    public float amount;
    /// The offset the base maps take where the undistorted mask swipes.
    public float2 offset;
};

/// The swipe's falloff: smoothstep between the falloff's ends.
float hollowSwipe(float mask)
{
    float swipe = saturate((mask - mat(HollowMaskSwipeFalloffMin)) /
                           (mat(HollowMaskSwipeFalloffMax) - mat(HollowMaskSwipeFalloffMin)));
    return saturate(d4SmoothCurve(swipe));
}

/// The distortion map (at @p distortionUv) pushes the mask's, the layer's and the base
/// maps' UVs, each by its own strength; @p layerRow and @p albedoRow are the CBMatTex
/// rows of the layer's UV and its albedo.
public D4HollowLayer d4Hollow(float2 uv0, float2 distortionUv, uint layerRow, uint albedoRow)
{
    float2 distortion = (d4SampleWith(tex105, uvNoiseSampler, distortionUv).xy * 2.0 - 1.0) *
                        float2(mat(UVDistortionGlobalUStrengthHollow), mat(UVDistortionGlobalVStrengthHollow)) *
                        mat(UVDistortionGlobalStrengthHollow);
    float bias = mat(HollowMask) * 2.0 - 1.0;
    float maskStrength = mat(UVDistortionHollowMask), layerStrength = mat(UVDistortionHollowLayer);
    D4HollowLayer hollow;
    hollow.uv = d4MatTexTransform(layerRow, mad(distortion, float2(layerStrength, layerStrength), uv0));
    hollow.albedo = d4Sample(tex13, d4MatTexTransform(albedoRow, hollow.uv));
    hollow.amount = hollowSwipe(saturate(bias + d4Sample(tex221, mad(float2(maskStrength, maskStrength), distortion, uv0)).x)) *
                    hollow.albedo.w;
    hollow.offset = (distortion * mat(UVDistortionBaseLayerHollow)) * hollowSwipe(saturate(bias + d4Sample(tex221, uv0).x));
    return hollow;
}

/// The hero surface with the hollow layer's albedo, normal, roughness, metal and
/// emissive mask over its own.
public struct HeroHollow<D : IHeroDissolve> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 uvC = i.texcoord19(), uvD = i.texcoord20();
        float2 uvDye = i.texcoord21().xy;
        float vertexMask = i.texcoord10().z;

        D4HollowLayer hollow = d4Hollow(uv0, i.texcoord15().xy, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float amount = hollow.amount;
        float2 uvBase = hollow.offset + i.texcoord12().xy, uvBase0 = hollow.offset + uv0;

        D4DetailSets sets = D4DetailSets(uvDye, uvC.xy, uvC.zw, uvD.zw);

        // Normal: the layer's over the base where it shows, then each detail set's.
        float3 baseN = lerp(d4UnpackNormal(d4Sample(normal, uvBase).xy),
                            d4UnpackNormal(d4Sample(tex48, d4MatTexTransform(D4_MATTEX_HOLLOW_NORMAL, hollow.uv)).xy), amount);
        float3 n = sets.laidStepwise(baseN);

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvBase).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0);

        // The dye, over the layered albedo and roughness.
        float4 albedoBase = d4Sample(albedo, hollow.offset + i.texcoord11().zw);
        float3 albedoMap = lerp(albedoBase.xyz, hollow.albedo.xyz, amount);
        D4Dye dye = D4Dye(uv0, sets.mask, albedoMap,
                          lerp(d4Sample(roughness, uvBase0).x,
                               d4Sample(tex113, d4MatTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, hollow.uv)).x, amount));

        // Emission: the layered mask (optionally sharpened), the fresnel-weighted map and the colour.
        float emMask = lerp(d4Sample(tex86, uvBase0).x,
                            d4Sample(tex202, d4MatTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, hollow.uv)).x, amount);
        float twoSided = mat(FresnelDoubleSided);
        float mask = d4EmissiveSharpen(emMask);
        float emMap = d4ActorEmissiveMap(i.texcoord14().zw, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord16().xy, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5
                             ? dye.tex.z
                             : lerp(d4Sample(metal, hollow.offset + i.texcoord11().xy).x,
                                    d4Sample(tex117, d4MatTexTransform(D4_MATTEX_HOLLOW_METAL, hollow.uv)).x, amount);
        float metalness = metalMap - metalMap * blood;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);
        float4 over = d4ActorOverrideColor();

        D4ActorSurface s;
        s.albedo = lerp(lit, over.xyz, over.w * glow);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                             d4BloodEmissionScale(blood) +
                         hit.emission()) / d4Exposure(tex151, exposureSampler) + glow;
        s.visible = d4FadeKept(i);
        s.alpha = D.alpha(albedoBase.w, d4BoundsAngle(obj), i);
        return s;
    }
};

/// `hollow_monster_opaque`: the monster's surface under the hollow layer, ordered as the
/// dissolve's (the override colour before the flash, on the rim of the unfrosted
/// normal, its glow inside the exposure) and frosted as the hero's.
public struct HollowMonster : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;

        D4HollowLayer hollow = d4Hollow(uv0, i.texcoord15().xy, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float amount = hollow.amount;
        float2 uvBase = hollow.offset + i.texcoord12().zw, uvBase0 = hollow.offset + uv0;

        // Normal: the layer's over the base where it shows.
        float3 n = lerp(d4UnpackNormal(d4Sample(normal, uvBase).xy),
                        d4UnpackNormal(d4Sample(tex48, d4MatTexTransform(D4_MATTEX_HOLLOW_NORMAL, hollow.uv)).xy), amount);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvBase).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0);
        float3 nFrosted = d4FrostNormal(n, frost, obj);

        // Emission: the layered mask, the fresnel-weighted map and the colour.
        float mask = lerp(d4Sample(tex86, uvBase0).x,
                          d4Sample(tex202, d4MatTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, hollow.uv)).x, amount);
        float emMap = d4ActorEmissiveMap(i.texcoord14().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord16().xy, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = lerp(d4Sample(metal, hollow.offset + i.texcoord11().xy).x,
                              d4Sample(tex117, d4MatTexTransform(D4_MATTEX_HOLLOW_METAL, hollow.uv)).x, amount);
        float metalness = metalMap - metalMap * blood;
        float wet = d4ActorWetness();
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        // Albedo: the layered map, the skin colour where the material says so, toward the
        // emissive colour, then blood, the override colour, the flash, wetness and frost.
        float4 albedoBase = d4Sample(albedo, hollow.offset + i.texcoord11().zw);
        float3 base = lerp(albedoBase.xyz, hollow.albedo.xyz, amount);
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        color = d4VertexColorTinted(color, i);
        color = d4Frosted(color * d4WetDarken(metalness, wet), frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float rough = lerp(d4Sample(roughness, uvBase0).x,
                           d4Sample(tex113, d4MatTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, hollow.uv)).x, amount);
        float roughWet = d4BloodiedRoughness(rough, blood) * d4WetRoughness(metalness, wet);
        float emTerm = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             d4BloodEmissionScale(blood) *
                                 (skin ? mat(EmissiveMin) * (1.0 - emTerm) + emTerm : emTerm)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoBase.w;
        return s;
    }
};
