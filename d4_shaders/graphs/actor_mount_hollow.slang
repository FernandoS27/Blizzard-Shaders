// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' hollow (`mount_opaque_pbr_hollow`): the hollow layer swiped in over the
// mount's surface, the base maps pushed by its distortion where the mask is.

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

/// Metal and albedo in TEXCOORD11, AO and the normal on 12's zw, the distortion on 14's
/// zw, the emissive map on 15's xy and its colour on 16's xy, the detail sets in 19 and
/// 20, the dye mask on 21's xy.
public struct MountHollow : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float4 uvC = i.texcoord19(), uvD = i.texcoord20();
        float2 uvDye = i.texcoord21().xy;
        float vertexMask = i.texcoord10().z;

        D4HollowLayer hollow = d4Hollow(uv0, i.texcoord14().zw, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float amount = hollow.amount;
        float2 uvBase = hollow.offset + i.texcoord12().zw, uvBase0 = hollow.offset + uv0;

        D4DetailSets sets = D4DetailSets(uvDye, uvC.xy, uvD.xy, uvD.zw);

        // Normal: the layer's over the base where it shows, then each detail set's.
        float3 baseN = lerp(d4UnpackNormal(d4Sample(normal, uvBase).xy),
                            d4UnpackNormal(d4Sample(tex48, d4MatTexTransform(D4_MATTEX_HOLLOW_NORMAL, hollow.uv)).xy), amount);
        float3 n = D4DetailNormal(baseN, sets.normal1()).overStepwise(sets.normal2()).over(sets.normal3()).unit();

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvBase).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The dye, over the layered albedo and roughness.
        float4 albedoBase = d4Sample(albedo, hollow.offset + i.texcoord11().zw);
        float3 albedoMap = lerp(albedoBase.xyz, hollow.albedo.xyz, amount);
        D4Dye dye = D4Dye(uv0, sets.mask, albedoMap,
                          lerp(d4Sample(roughness, uvBase0).x,
                               d4Sample(tex113, d4MatTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, hollow.uv)).x, amount));
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5
                              ? dye.tex.z
                              : lerp(d4Sample(metal, hollow.offset + i.texcoord11().xy).x,
                                     d4Sample(tex117, d4MatTexTransform(D4_MATTEX_HOLLOW_METAL, hollow.uv)).x, amount);

        // Emission: the layered mask, the fresnel-weighted map and the colour.
        float mask = lerp(d4Sample(tex86, uvBase0).x,
                          d4Sample(tex202, d4MatTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, hollow.uv)).x, amount);
        float emMap = d4ActorEmissiveMap(i.texcoord15().xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(i.texcoord16().xy, obj, i)
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 overrideColor = d4ActorOverrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's, an ice tint and normal.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0);
        float3 nFrost = d4FrostNormal(n, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughDetail * d4WetRoughness(metalness, wet), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0)) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = albedoBase.w;
        return s;
    }
};
