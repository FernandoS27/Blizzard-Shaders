// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `npc_opaque_cloth`: the NPC surface with the three detail sets, the dye without its
// opacity, and the cloth's sheen and flow map's anisotropy.

#include "prelude.slangh"

struct NpcClothUvs
{
    float vertexMask;
    float2 metal, subsurfaceMask, ao, albedo, normal, detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, subsurfaceMask);
        split(i.texcoord13(), ao, albedo);
        split(i.texcoord14(), normal, detail1);
        split(i.texcoord15(), detail2, detail3);
        dyeMask = i.texcoord16().xy;
    }
};

/// Metal and the skin mask in TEXCOORD12, AO and albedo in 13, the normal in 14's xy, the
/// detail sets on 14's zw to 16's xy (the dye mask last); the flow map read at its origin.
public struct NpcCloth : actor::IAnisoGraph
{
    public static float3 flow(Interpolants i)
    {
        float2 flowXy = toSigned(sampleMap(flowMap, float2(0.0, 0.0)).xy);
        return float3(flowXy, mat(AnisoFlowMapStrength));
    }

    public static actor::Surface evaluate(Interpolants i)
    {
        NpcClothUvs uv = NpcClothUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        // Which of three detail sets the dye mask's channel takes, each laid over the
        // normal in turn, as the mount's.
        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));
        float3 viewNormal = mul(n, px.tbn);

        float nDotV = dot(px.viewVec, normalize(viewNormal));

        // The dye: as the hero's.
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);
        float roughDetail = sets.roughness(dye.roughness);
        float3 base = dye.color;
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
             mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(base * chrFresnel * mat(CharacterFresnelToggle) + base);

        // The skin's recolour, in HSV, where the skin mask is set.
        float4 skin = actor::skinRecolor();
        float3 recolored = saturate(hsvToRgb(hsvShift(rgbToHsv(color), skin.x, skin.y, skin.z)) * skin.w);
        color = lerp(color, recolored, sampleMap(subsurfaceMaskMap, uv.subsurfaceMask).x);

        actor::HitFlash hit = px.hit(viewNormal);

        actor::Blood blood = px.blood();
        float height = actor::boundsHeight(px.objectPos);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? 0.0 : sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = blood.albedo(color);
        color = rim.over(color);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrosted = frost.normal(n, px.objectPos);

        float highlightFresnel = actor::highlightFresnel(dot(px.viewVec, normalize(px.geomNormal)));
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
        float3 fuzzy = actor::clothFuzz(lit, px.viewDir, normalize(mul(nFrosted, px.tbn)), mat(FuzzyShadingEffect),
                                        mat(FuzzyShadingPower));
        s.albedo = lerp(fuzzy, lit, saturate((s.metal + 1.0) - sampleMap(actor::clothMaskMap, px.uv0.xy).x));
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, px.tbn);
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) + blood.emissionScale() *
                                    sampleMap(emissiveMaskMap, uvEm).x);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
