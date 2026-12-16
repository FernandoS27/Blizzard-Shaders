// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_skin_frozenSwipe`: `monster_opaque_skin` frozen by a swipe up the bounds
// (over time, or with the dissolve): behind it an ice normal, an ice colour (by the
// albedo's alpha and the vertex colour, as the monster freezes) snowed on from above,
// ice's roughness and glow, and a shading model of its own (5).

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

public struct MonsterFrozenSwipe : ID4ActorModelGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i, out uint model, out float3 translucency)
    {
        MonsterUvs uv = MonsterLayoutSkin.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        // The swipe: the progress up the bounds, its edge noised and smoothed.
        float progress = mat(DissolveAnimationMethod) == 1.0 ? mat(CharacterDissolve) * 2.0 : d4AppearanceAge() * mat(Speed);
        float noise = d4Sample(tex97, float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))).x;
        float lo = mad(mat(SwipeSmoothness), -0.5, 0.5), hi = mad(mat(SwipeSmoothness), 0.5, 0.5);
        float edge = saturate((((progress - d4BoundsAt(obj, 2)) + mat(SwipeNoiseContribution) * (noise * 2.0 - 1.0)) - lo) /
                              (hi - lo));
        float swipe = d4SmoothCurve(edge);

        // The ice normal laid over the mapped one, behind the swipe.
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float zb = d4NormalZ(nb);
        float2 ni = d4Sample(tex159, uv0.xy * 3.0).xy * 2.0 - 1.0;
        float zi = d4NormalZ(ni);
        float3 n = float3(nb, zb);
        float3 ice = normalize(float3(nb.x * zi + zb * ni.x, nb.y * zi + zb * ni.y, zb * zi));
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(lerp(n, ice, swipe), tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // Snow: where the unswiped normal faces up in the world.
        float3 worldN = mul((float3x3)d4InverseView(), mul(n, tbn));
        float top = saturate(saturate(d4Pow(saturate((saturate(dot(float3(0.0, 0.0, 1.0), worldN)) - 0.300000012) * 2.0), 8.5)));
        // The ice's fresnel, squared.
        float iceDot = dot(v, normalize(mul(ice, tbn)));
        float iceFresnel = (1.0 - iceDot) - (abs(iceDot) - iceDot) * (mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0);
        iceFresnel = saturate(iceFresnel * iceFresnel);

        float flash = d4HitFlashFresnel(nv, g, vd);

        float mask = MonsterSkinPlain.emissiveMask(uv0, i);
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex160, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = (metalMap - metalMap * blood) + ((blood - top) * swipe) * metalMap;
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow.
        float frost = MonsterSkinPlain.frost(d4FrostCoverFlat(vertexMask, obj, uv0.xy), uv) * d4ActorSurfaceState().y;

        // Frozen: the albedo toward the ice's colour as the monster freezes, snowed on.
        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float iceTint = albedoMap.w * i.color0().x;
        float3 iceColor = float3((iceFresnel * 0.108710997) * iceTint, (iceFresnel * asfloat(0x3EE78DD7u) + 0.00120199996) * iceTint,
                                 (iceFresnel * 0.589851975 + 0.0025859999) * iceTint);
        float iceAmount = max(d4DeathDarkenHeld() >= 0.00999999978 ? 0.0 : 1.0, saturate(gAppearance[5].y * 4.0));
        float3 frozen = lerp(lerp(albedoMap.xyz, iceColor, iceAmount), float3(0.373614997, 0.827726007, 0.899384975), top);

        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = lerp(lerp(color, mat(BloodColor).xyz, blood), frozen, swipe);
        float wet = d4ActorWetness();
        color = hit.over(color);
        color = lerp(color, over.xyz, over.w * glow) * d4WetDarkenMonster(metalness, wet);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

        float em = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                   d4BloodEmissionScale(blood);
        float iceGlow = ((1.0 - iceFresnel) * 0.0700000003) * iceAmount + mask;
        float frozenEm = iceGlow - iceGlow * top;
        float rough = d4BloodiedRoughness(d4Sample(roughness, uv0.xy).x, blood);
        float iceRough = (0.899999976 - d4Sample(tex161, uv0.xy * 3.0).x) * top + 0.100000001;

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = lerp(rough, iceRough, swipe) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         ((hit.emission() + glow) + em) + (frozenEm - em) * swipe) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;

        float translucent = saturate(max(d4Sample(tex104, uv.translucency).x * mat(TranslucencyIntensity),
                                         mat(TranslucencyMinimumBrightness)));
        translucency = lerp(mat(TranslucencyColorHero).xyz * translucent, 0.5 - top * 0.5, swipe);
        model = swipe > 0.5 ? 5u : (d4Sample(tex145, uv.subsurface).x > 0.5 ? 1u : 0u);
        return s;
    }
};
