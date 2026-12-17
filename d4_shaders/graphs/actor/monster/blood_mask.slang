// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The monsters' skin with a fluid mask (`monster_opaque_skin_layeredDissolve_bloodMask`):
// the layered dissolve's mask lays the first layer's colour, a metalness and a roughness
// of their own where it is clear; the dissolve map alone cuts the alpha.

#include "prelude.slangh"
__include "graphs/actor/monster/skin";

/// The skin as `MonsterSkin<MonsterLayoutSkinLayered, ...>` lays it, the fluid where
/// the mask (texture 97) is clear.
public struct MonsterSkinBloodMask : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = MonsterLayoutSkinLayered.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = MonsterSkinPlain.vertexMask(i);

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        float mask = MonsterSkinPlain.emissiveMask(px.uv0, i);
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        // The fluid: the mask's whole part, and its edge sharpened.
        float fluidMap = sampleMap(actor::dissolveNoiseMap, uv.dissolveNoise).x;
        float fluid = saturate(floor(fluidMap) + saturate((mat(ColorLerp) - 1.0) + fluidMap) * mat(BlendSharpness));

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float metalness = lerp(mat(FluidMetalness), metalMap - metalMap * blood.cover, fluid);
        float height = actor::boundsHeight(px.objectPos);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));

        actor::Frost frost =
            actor::Frost(MonsterSkinPlain.frost(actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy), uv) *
                         actor::surfaceState().y);

        float3 color = em.over(sampleMap(albedo, uv.maps.albedo).xyz);
        color = lerp(mat(DissolveLayer1Color).xyz, blood.albedo(color), fluid);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color) * wet.darkening(metalness);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        color = frost.albedo(color);
        float3 highlight = actor::highlightColor() * highlightFresnel;

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float rough = blood.roughness(sampleMap(roughness, MonsterSkinPlain.roughnessUv(px.uv0, i)).x);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(mat(FluidRoughness), rough, fluid) * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) + em.term() * blood.emissionScale());
        s.visible = fadeKept(i);
        float cut = saturate(toSigned(mat(AlphaDissolve)) + sampleMap(actor::dissolveSwipeMap, uv.dissolveSwipe).x);
        s.alpha = asSwitch(cut) * sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
