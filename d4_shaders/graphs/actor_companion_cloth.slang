// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The companions' cloth (`companion_opaque_alphatest_cloth`): the companion's surface
// with the override on the rim twice, the cloth's fuzzy sheen, and a flow map read at
// its origin along the vertex tangent frame.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and AO in TEXCOORD12, the emissive map and albedo in 13, the normal and the
/// emissive colour in 14.
public struct CompanionCloth : ID4ActorAnisoGraph
{
    public static float3 flow(D4Interpolants i)
    {
        float2 f = d4Sample(tex88, float2(0.0, 0.0)).xy * 2.0 - 1.0;
        return float3(f, mat(AnisoFlowMapStrength));
    }

    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;

        float aoMap = d4Sample(ao, i.texcoord12().zw).x;
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, aoMap, obj, uv0.xy);

        // The base normal alone (the frost folds its unpacking's offset).
        float2 nb2 = d4Sample(normal, i.texcoord14().xy).xy * 2.0;
        float2 nb = nb2 - 1.0;
        float zb = d4NormalZ(nb);
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(float3(nb, zb), tbn);
        float3 nf = d4FrostNormalFromRaw(nb2, nb, zb, frost, obj);
        float3 nvf = mul(nf, tbn);
        float3 nfin = normalize(nvf);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float fresnel = d4ActorFresnel(dot(v, normalize(nv)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emMap = d4ActorEmissiveMap(i.texcoord13().xy, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, i.texcoord14().zw, D4_MATTEX_EMISSIVE);

        float4 albedoMap = d4Sample(albedo, i.texcoord13().zw);
        float rough = d4Sample(roughness, uv0.xy).x;
        float metalMap = d4Sample(metal, i.texcoord12().xy).x;
        float lift = ((d4Sample(worldDyeMask, uv0.xy).x * fresnel) * mat(FresnelStrength)) * rough;
        float3 color = lerp(albedoMap.xyz, emColor, mat(EmissiveColorLerp) * mask + emMap);
        color = saturate((color * lift) * mat(CharacterFresnelToggle) + color);
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float wet = d4ActorWetness();
        color = color * d4WetDarken(metalMap, wet);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float glow = d4ActorRimGlow(nfin, height);
        float3 overlaid = lerp(d4Highlighted(color, highlight), over.xyz, over.w * glow);
        float3 fuzzy = d4ClothFuzz(overlaid, vd, nfin, mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        float roughWet = d4WetRoughness(metalMap, wet) * rough;

        D4ActorSurface s;
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalMap, frost);
        s.albedo = lerp(fuzzy, overlaid, saturate((s.metal + 1.0) - d4Sample(tex108, uv0.xy).x));
        s.ao = mat(AOMultiplier) * aoMap;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier) + glowBefore) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = d4FadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
