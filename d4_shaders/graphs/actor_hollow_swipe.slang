// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_hollowSwipe`: the hollow monster with the noise vertex animation
// (graphs/actor_hollow_monster.slang), its interpolants from TEXCOORD10 on one register
// down, swiped in from the bottom of its bounds over time; the albedo's alpha unused.

implementing d4_shaders;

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

/// The swipe: the bounds' height against the clock (or the dissolve, as the material
/// animates it), broken by a noise wrapped about the bounds and smoothed.
float hollowSwipeIn(float4 obj)
{
    float noise = d4Sample(tex97, float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))).x;
    float clock = mat(DissolveAnimationMethod) == 1.0 ? mat(CharacterDissolve) * 2.0 : d4AppearanceAge() * mat(Speed);
    float x = (clock - d4BoundsAt(obj, 2)) + mat(SwipeNoiseContribution) * (noise * 2.0 - 1.0);
    float lo = mad(mat(SwipeSmoothness), -0.5, 0.5);
    float s = saturate((x - lo) / (mad(mat(SwipeSmoothness), 0.5, 0.5) - lo));
    return d4SmoothCurve(s);
}

public struct HollowMonsterSwipe : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float vertexMask = i.texcoord10().z;

        D4HollowLayer h = d4Hollow(uv0, i.texcoord15().xy, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float m = h.amount;
        float2 uvBase = h.offset + i.texcoord12().zw, uvBase0 = h.offset + uv0;

        float3 n = lerp(d4UnpackNormal(d4Sample(normal, uvBase).xy),
                        d4UnpackNormal(d4Sample(tex48, d4MatTexTransform(D4_MATTEX_HOLLOW_NORMAL, h.uv)).xy), m);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvBase).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0);
        float3 nf = d4FrostNormal(n, frost, obj);

        float mask = lerp(d4Sample(tex86, uvBase0).x, d4Sample(tex202, d4MatTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, h.uv)).x, m);
        float emMap = d4ActorEmissiveMap(i.texcoord14().zw, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord16().xy, D4_MATTEX_EMISSIVE);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float metalMap = lerp(d4Sample(metal, h.offset + i.texcoord11().xy).x,
                              d4Sample(tex117, d4MatTexTransform(D4_MATTEX_HOLLOW_METAL, h.uv)).x, m);
        float metalness = metalMap - metalMap * blood;
        float wet = d4ActorWetness();

        float4 albedoBase = d4Sample(albedo, h.offset + i.texcoord11().zw);
        float3 base = lerp(albedoBase.xyz, h.albedo.xyz, m);
        bool skin = mat(SkinEmissive) > 0.5;
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = hit.over(color);
        color = d4VertexColorTinted(color, i);
        color = d4Frosted(color * d4WetDarken(metalness, wet), frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float rough = lerp(d4Sample(roughness, uvBase0).x,
                           d4Sample(tex113, d4MatTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, h.uv)).x, m);
        float roughWet = d4BloodiedRoughness(rough, blood) * d4WetRoughness(metalness, wet);
        float em = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4BloodEmissionScale(blood) * (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) +
                             hit.emission()) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = hollowSwipeIn(obj);
        return s;
    }
};
