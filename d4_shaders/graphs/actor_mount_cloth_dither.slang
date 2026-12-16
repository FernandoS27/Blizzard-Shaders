// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' dithered fuzzy cloth (`mount_opaque_pbr_cloth_fuzzy_dithered`): the fuzzy
// cloth without detail maps, its albedo's alpha dithered against the blue noise.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the dye mask and the flow
/// map in 14, the emissive map and its colour in 15.
public struct MountClothFuzzyDithered : ID4ActorAnisoGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13();
        float vertexMask = i.texcoord11().z;

        float2 nbRaw = d4Sample(normal, uvB.zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(nb, zb), tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The dye: as the hero's.
        float4 albedoTex = d4Sample(albedo, uvA.zw);
        D4Dye dye = D4Dye(uv0.xy, d4Sample(tex54, i.texcoord14().xy).x, albedoTex.xyz, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(i.texcoord15().xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(i.texcoord15().zw, obj, i)
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        float3 base = dye.over(albedoTex.xyz);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's tint; the ice bends the map's normal as the hair's.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nvf = mul(d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj), tbn);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        D4ActorSurface s;
        s.roughness = d4FrostedRoughness(d4WetRoughness(metalness, wet) * dye.roughness, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, float4(0.0, 0.0, 0.0, 0.0)) + glow) /
                     d4Exposure(tex151, exposureSampler);
        float3 overlaid = d4DarkenAndHighlight(color, death, highlight);
        s.albedo = overlaid;
        HeroFinishIn f;
        f.v = v;
        f.nvf = nvf;
        f.nfin = normalize(nvf);
        f.g = g;
        f.dyeMaskUv = i.texcoord14().xy;
        HeroFinishFuzz.finish(s, overlaid, f, i);

        // The blue noise's step this frame, which the fade and the albedo's alpha both dither by.
        float dither = d4DitherNoise(i.position().xy);
        s.visible = i.color1().x >= dither * 0.995999992 + 0.00200000405;
        s.alpha = albedoTex.w > mat(NoiseOffset) + dither * mat(NoiseScale) ? 1.0 : 0.0;
        return s;
    }
    public static float3 flow(D4Interpolants i)
    {
        return float3(d4Sample(tex88, i.texcoord14().zw).xy * 2.0 - 1.0, mat(AnisoFlowMapStrength));
    }
};
