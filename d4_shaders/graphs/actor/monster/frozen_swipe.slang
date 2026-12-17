// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_skin_frozenSwipe`: `monster_opaque_skin` frozen by a swipe up the bounds
// (over time, or with the dissolve): behind it an ice normal, an ice colour (by the
// albedo's alpha and the vertex colour, as the monster freezes) snowed on from above,
// ice's roughness and glow, and a shading model of its own (5).

#include "prelude.slangh"
__include "graphs/actor/monster/skin";

/// The ice maps' tiling, the top's start and power, the ice's fresnel colour (each
/// channel's scale and bias), the swipe's gain, the top's colour, the ice's glow and its
/// roughness's range.
static const float kFrozenIceTiling = 3.0;
static const float kFrozenTopStart = 0.3;
static const float kFrozenTopPower = 8.5;
static const float kFrozenIceRed = 0.108711;
static const float kFrozenIceGreen = asfloat(0x3EE78DD7u);
static const float kFrozenIceGreenBias = 0.001202;
static const float kFrozenIceBlue = 0.589852;
static const float kFrozenIceBlueBias = 0.002586;
static const float kFrozenHeldMin = 0.01;
static const float kFrozenSwipeGain = 4.0;
static const float3 kFrozenTop = float3(0.373615, 0.827726, 0.899385);
static const float kFrozenIceGlow = 0.07;
static const float kFrozenIceRoughTop = 0.9;
static const float kFrozenIceRoughBase = 0.1;

struct MonsterFrozenSwipeUvs
{
    float vertexMask;
    [ForceInline] __init(Interpolants i) { vertexMask = i.texcoord11().z; }
};

public struct MonsterFrozenSwipe : actor::IModelGraph
{
    public static actor::Surface evaluate(Interpolants i, out gbuffer::ShadingModel model, out float3 translucency)
    {
        MonsterFrozenSwipeUvs uvs = MonsterFrozenSwipeUvs(i);
        MonsterUvs uv = MonsterLayoutSkin.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;

        // The swipe: the progress up the bounds, its edge noised and smoothed.
        float progress = mat(DissolveAnimationMethod) == DissolveDriver.Value ? mat(CharacterDissolve) * 2.0 :
                         appearance::age() * mat(Speed);
        float noise = sampleMap(actor::dissolveNoiseMap, actor::boundsCylinderUv(px.objectPos)).x;
        float lo = mad(mat(SwipeSmoothness), -0.5, 0.5), hi = mad(mat(SwipeSmoothness), 0.5, 0.5);
        float edge =
            saturate((((progress - actor::boundsAt(px.objectPos, 2)) + mat(SwipeNoiseContribution) * toSigned(noise)) -
                      lo) / (hi - lo));
        float swipe = smoothCurve(edge);

        // The ice normal laid over the mapped one, behind the swipe.
        float2 baseXy = toSigned(sampleMap(normal, uv.maps.normal).xy);
        float baseZ = normalZ(baseXy);
        float2 ni = toSigned(sampleMap(actor::iceNormalMap, px.uv0.xy * kFrozenIceTiling).xy);
        float zi = normalZ(ni);
        float3 n = float3(baseXy, baseZ);
        float3 ice = normalize(float3(baseXy.x * zi + baseZ * ni.x, baseXy.y * zi + baseZ * ni.y, baseZ * zi));
        float3 viewNormal = mul(lerp(n, ice, swipe), px.tbn);

        // Snow: where the unswiped normal faces up in the world.
        float3 worldN = mul((float3x3)scene::inverseView(), mul(n, px.tbn));
        float top =
            saturate(saturate(powExp2(saturate((saturate(dot(float3(0.0, 0.0, 1.0), worldN)) - kFrozenTopStart) * 2.0),
                                      kFrozenTopPower)));
        // The ice's fresnel, squared.
        float iceDot = dot(px.viewVec, normalize(mul(ice, px.tbn)));
        float iceFresnel = (1.0 - iceDot) - (abs(iceDot) - iceDot) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
        iceFresnel = saturate(iceFresnel * iceFresnel);

        float mask = MonsterSkinPlain.emissiveMask(px.uv0, i);
        float emMap = actor::emissiveMap(uv.maps.emissive, px.gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(px.objectPos) :
                         uv.maps.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         sampleMap(actor::emissiveColorMap, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        actor::Blood blood = actor::Blood(actor::bloodMap2, px.objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = (metalMap - metalMap * blood.cover) + ((blood.cover - top) * swipe) * metalMap;
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        // Frost: an ice tint where the frozen state and the vertex mask allow.
        actor::Frost frost =
            actor::Frost(MonsterSkinPlain.frost(actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy), uv) *
                         actor::surfaceState().y);

        // Frozen: the albedo toward the ice's colour as the monster freezes, snowed on.
        float4 albedoMap = sampleMap(albedo, uv.maps.albedo);
        float iceTint = albedoMap.w * i.color0().x;
        float3 iceColor = float3((iceFresnel * kFrozenIceRed) * iceTint,
                                 (iceFresnel * kFrozenIceGreen + kFrozenIceGreenBias) * iceTint,
                                 (iceFresnel * kFrozenIceBlue + kFrozenIceBlueBias) * iceTint);
        float iceAmount = max(actor::deathDarkenHeld() >= kFrozenHeldMin ? 0.0 : 1.0,
                              saturate(appearance::frozenSwipe() * kFrozenSwipeGain));
        float3 frozen = lerp(lerp(albedoMap.xyz, iceColor, iceAmount), kFrozenTop, top);

        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = lerp(blood.albedo(color), frozen, swipe);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color);
        color = rim.over(color) * wet.darkening(metalness);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        float em = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                   blood.emissionScale();
        float iceGlow = ((1.0 - iceFresnel) * kFrozenIceGlow) * iceAmount + mask;
        float frozenEm = iceGlow - iceGlow * top;
        float rough = blood.roughness(sampleMap(roughness, px.uv0.xy).x);
        float iceRough = (kFrozenIceRoughTop - sampleMap(actor::iceRoughnessMap, px.uv0.xy * kFrozenIceTiling).x) *
                         top + kFrozenIceRoughBase;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(rough, iceRough, swipe) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, ((hit.emission() + rim.glow) + em) + (frozenEm - em) * swipe);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;

        float translucent =
            saturate(max(sampleMap(actor::translucencyMap, uv.translucency).x * mat(TranslucencyIntensity),
                                         mat(TranslucencyMinimumBrightness)));
        translucency = lerp(mat(TranslucencyColorHero).xyz * translucent, 0.5 - top * 0.5, swipe);
        model = swipe > 0.5 ? gbuffer::ShadingModel.ProfiledFull
                            :
                                (sampleMap(subsurfaceMaskMap, uv.subsurface).x > 0.5 ? gbuffer::ShadingModel.Skin :
                                 gbuffer::ShadingModel.Standard);
        return s;
    }
};
