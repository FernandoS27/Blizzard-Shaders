// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `npc_opaque_cloth`: the NPC surface with the three detail sets, the dye without its
// opacity, and the cloth's sheen and flow map's anisotropy.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Metal and the skin mask in TEXCOORD12, AO and albedo in 13, the normal in 14's xy, the
/// detail sets on 14's zw to 16's xy (the dye mask last); the flow map read at its origin.
public struct NpcCloth : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        float2 flowXy = sampleMap(tex88, float2(0.0, 0.0)).xy * 2.0 - 1.0;
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = i.texcoord12(), uvB = i.texcoord13();
        float4 uvC = float4(i.texcoord14().zw, i.texcoord15().xy), uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord11().z;

        // Which of three detail sets the dye mask's channel takes, each laid over the
        // normal in turn, as the mount's.
        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);
        float3 n = sets.laid(unpackNormal(sampleMap(normal, i.texcoord14().xy).xy));
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));

        // The dye: as the hero's.
        float3 albedoMap = sampleMap(albedo, uvB.zw).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);
        float roughDetail = sets.roughness(dye.roughness);
        float3 base = dye.color;
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(base * chrFresnel * mat(CharacterFresnelToggle) + base);

        // The skin's recolour, in HSV, where the skin mask is set.
        float4 skin = actor::skinRecolor();
        float3 recolored = saturate(hsvToRgb(hsvShift(rgbToHsv(color), skin.x, skin.y, skin.z)) * skin.w);
        color = lerp(color, recolored, sampleMap(tex145, uvA.zw).x);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? 0.0 : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = blood.albedo(color);
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        float ao = sampleMap(ao, uvB.xy).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrosted = frost.normal(n, objectPos);

        float highlightFresnel = actor::highlightFresnel(dot(viewVec, normalize(geomNormal)));
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = frost.albedo(color);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float skinRough = mat(SkinRoughness) + roughDetail;
        float roughWet = blood.roughness(skinRough) * wet.smoothing(metalness);

        actor::Surface s;
        float3 lit = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        // The sheen where the cloth mask and the metal leave it.
        float3 fuzzy = actor::clothFuzz(lit, viewDir, normalize(mul(nFrosted, tbn)), mat(FuzzyShadingEffect), mat(FuzzyShadingPower));
        s.albedo = lerp(fuzzy, lit, saturate((s.metal + 1.0) - sampleMap(tex108, uv0.xy).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             blood.emissionScale() * sampleMap(tex86, uvEm).x) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uvB.zw).w;
        return s;
    }
};
