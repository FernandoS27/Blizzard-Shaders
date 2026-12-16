// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_skin_frozenSwipe`: `monster_opaque_skin` frozen by a swipe up the bounds
// (over time, or with the dissolve): behind it an ice normal, an ice colour (by the
// albedo's alpha and the vertex colour, as the monster freezes) snowed on from above,
// ice's roughness and glow, and a shading model of its own (5).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

public struct MonsterFrozenSwipe : actor::IModelGraph
{
    public static actor::Surface evaluate(Interpolants i, out gbuffer::ShadingModel model, out float3 translucency)
    {
        MonsterUvs uv = MonsterLayoutSkin.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        // The swipe: the progress up the bounds, its edge noised and smoothed.
        float progress = mat(DissolveAnimationMethod) == DissolveDriver.Value ? mat(CharacterDissolve) * 2.0 : appearance::age() * mat(Speed);
        float noise = sampleMap(tex97, actor::boundsCylinderUv(objectPos)).x;
        float lo = mad(mat(SwipeSmoothness), -0.5, 0.5), hi = mad(mat(SwipeSmoothness), 0.5, 0.5);
        float edge = saturate((((progress - actor::boundsAt(objectPos, 2)) + mat(SwipeNoiseContribution) * (noise * 2.0 - 1.0)) - lo) /
                              (hi - lo));
        float swipe = smoothCurve(edge);

        // The ice normal laid over the mapped one, behind the swipe.
        float2 baseXy = sampleMap(normal, uv.normal).xy * 2.0 - 1.0;
        float baseZ = normalZ(baseXy);
        float2 ni = sampleMap(tex159, uv0.xy * 3.0).xy * 2.0 - 1.0;
        float zi = normalZ(ni);
        float3 n = float3(baseXy, baseZ);
        float3 ice = normalize(float3(baseXy.x * zi + baseZ * ni.x, baseXy.y * zi + baseZ * ni.y, baseZ * zi));
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(lerp(n, ice, swipe), tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        // Snow: where the unswiped normal faces up in the world.
        float3 worldN = mul((float3x3)scene::inverseView(), mul(n, tbn));
        float top = saturate(saturate(powExp2(saturate((saturate(dot(float3(0.0, 0.0, 1.0), worldN)) - 0.300000012) * 2.0), 8.5)));
        // The ice's fresnel, squared.
        float iceDot = dot(viewVec, normalize(mul(ice, tbn)));
        float iceFresnel = (1.0 - iceDot) - (abs(iceDot) - iceDot) * (mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0);
        iceFresnel = saturate(iceFresnel * iceFresnel);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        float mask = MonsterSkinPlain.emissiveMask(uv0, i);
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(objectPos)
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? sampleMap(tex11, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        actor::Blood blood = actor::Blood(tex160, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = (metalMap - metalMap * blood.cover) + ((blood.cover - top) * swipe) * metalMap;
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(MonsterSkinPlain.frost(actor::frostCoverFlat(vertexMask, objectPos, uv0.xy), uv) * actor::surfaceState().y);

        // Frozen: the albedo toward the ice's colour as the monster freezes, snowed on.
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float iceTint = albedoMap.w * i.color0().x;
        float3 iceColor = float3((iceFresnel * 0.108710997) * iceTint, (iceFresnel * asfloat(0x3EE78DD7u) + 0.00120199996) * iceTint,
                                 (iceFresnel * 0.589851975 + 0.0025859999) * iceTint);
        float iceAmount = max(actor::deathDarkenHeld() >= 0.00999999978 ? 0.0 : 1.0, saturate(gAppearance[5].y * 4.0));
        float3 frozen = lerp(lerp(albedoMap.xyz, iceColor, iceAmount), float3(0.373614997, 0.827726007, 0.899384975), top);

        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = lerp(blood.albedo(color), frozen, swipe);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color);
        color = lerp(color, over.xyz, over.w * glow) * wet.darkening(metalness);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        float em = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                   blood.emissionScale();
        float iceGlow = ((1.0 - iceFresnel) * 0.0700000003) * iceAmount + mask;
        float frozenEm = iceGlow - iceGlow * top;
        float rough = blood.roughness(sampleMap(roughness, uv0.xy).x);
        float iceRough = (0.899999976 - sampleMap(tex161, uv0.xy * 3.0).x) * top + 0.100000001;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(rough, iceRough, swipe) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((hit.emission() + glow) + em) + (frozenEm - em) * swipe) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;

        float translucent = saturate(max(sampleMap(tex104, uv.translucency).x * mat(TranslucencyIntensity),
                                         mat(TranslucencyMinimumBrightness)));
        translucency = lerp(mat(TranslucencyColorHero).xyz * translucent, 0.5 - top * 0.5, swipe);
        model = swipe > 0.5 ? gbuffer::ShadingModel.ProfiledFull
                            : (sampleMap(tex145, uv.subsurface).x > 0.5 ? gbuffer::ShadingModel.Skin : gbuffer::ShadingModel.Standard);
        return s;
    }
};
