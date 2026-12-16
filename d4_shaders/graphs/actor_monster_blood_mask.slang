// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' skin with a fluid mask (`monster_opaque_skin_layeredDissolve_bloodMask`):
// the layered dissolve's mask lays the first layer's colour, a metalness and a roughness
// of their own where it is clear; the dissolve map alone cuts the alpha.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The skin as `MonsterSkin<MonsterLayoutSkinLayered, ...>` lays it, the fluid where
/// the mask (texture 97) is clear.
public struct MonsterSkinBloodMask : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutSkinLayered.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = MonsterSkinPlain.vertexMask(i);

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        float mask = MonsterSkinPlain.emissiveMask(uv0, i);
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);

        // The fluid: the mask's whole part, and its edge sharpened.
        float fluidMap = sampleMap(tex97, uv.dissolveNoise).x;
        float fluid = saturate(floor(fluidMap) + saturate((mat(ColorLerp) - 1.0) + fluidMap) * mat(BlendSharpness));

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = lerp(mat(FluidMetalness), metalMap - metalMap * blood.cover, fluid);
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();

        actor::Frost frost = actor::Frost(MonsterSkinPlain.frost(actor::frostCoverFlat(vertexMask, objectPos, uv0.xy), uv) * actor::surfaceState().y);

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = lerp(mat(DissolveLayer1Color).xyz, blood.albedo(color), fluid);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float rough = blood.roughness(sampleMap(roughness, MonsterSkinPlain.roughnessUv(uv0, i)).x);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(mat(FluidRoughness), rough, fluid) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 blood.emissionScale()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        float cut = saturate((mat(AlphaDissolve) * 2.0 - 1.0) + sampleMap(tex94, uv.dissolveSwipe).x);
        s.alpha = asSwitch(cut) * sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
