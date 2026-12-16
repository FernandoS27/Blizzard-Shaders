// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `npc_opaque_cloth`: the NPC surface with the three detail sets, the dye without its
// opacity, and the cloth's sheen and flow map's anisotropy.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and the skin mask in TEXCOORD12, AO and albedo in 13, the normal in 14's xy, the
/// detail sets on 14's zw to 16's xy (the dye mask last); the flow map read at its origin.
public struct NpcCloth : ID4ActorAnisoGraph
{
    public static float3 flow(D4Interpolants i)
    {
        float2 flowXy = d4Sample(tex88, float2(0.0, 0.0)).xy * 2.0 - 1.0;
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13();
        float4 uvC = float4(i.texcoord14().zw, i.texcoord15().xy), uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord11().z;

        // Which of three detail sets the dye mask's channel takes, each laid over the
        // normal in turn, as the mount's.
        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, i.texcoord14().xy).xy));
        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));

        // The dye: as the hero's.
        float3 albedoMap = d4Sample(albedo, uvB.zw).xyz;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);
        float roughDetail = sets.roughness(dye.roughness);
        float3 base = dye.color;
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(base * chrFresnel * mat(CharacterFresnelToggle) + base);

        // The skin's recolour, in HSV, where the skin mask is set.
        float4 skin = d4SkinRecolor();
        float3 recolored = saturate(d4HsvToRgb(d4HsvShift(d4RgbToHsv(color), skin.x, skin.y, skin.z)) * skin.w);
        color = lerp(color, recolored, d4Sample(tex145, uvA.zw).x);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? 0.0 : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's, an ice tint and normal.
        float ao = d4Sample(ao, uvB.xy).x;
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrosted = d4FrostNormal(n, frost, obj);

        float highlightFresnel = d4ActorHighlightFresnel(dot(v, normalize(g)));
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = d4Frosted(color, frost);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float skinRough = mat(SkinRoughness) + roughDetail;
        float roughWet = d4BloodiedRoughness(skinRough, blood) * d4WetRoughness(metalness, wet);

        D4ActorSurface s;
        float3 lit = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        // The sheen where the cloth mask and the metal leave it.
        float3 fuzzy = d4ClothFuzz(lit, vd, normalize(mul(nFrosted, tbn)), mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        s.albedo = lerp(fuzzy, lit, saturate((s.metal + 1.0) - d4Sample(tex108, uv0.xy).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             d4BloodEmissionScale(blood) * d4Sample(tex86, uvEm).x) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uvB.zw).w;
        return s;
    }
};
