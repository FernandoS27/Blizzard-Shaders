// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `boss_butcher_opaque_alphatest`: the plain monster (graphs/actor/monster/opaque.slang)
// with its own blood: two scrolls of a blood map around the bounds, raised by a power
// of the bloodiness, darken the albedo toward red. Its emissive mask is two maps, added
// or multiplied by the blend mode; no skin colour.

#include "prelude.slangh"

/// The blood streaks' scroll, and their two reads' tiling.
static const float kButcherScroll = 0.005;
static const float kButcherStreakTiling = 0.75;
static const float kButcherStreakFine = 3.0;

struct BossButcherUvs
{
    float vertexMask;
    float2 metal, albedo, ao, normal, emissiveMask, emissive, emissive2, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), metal, albedo);
        split(i.texcoord12(), ao, normal);
        split(i.texcoord13(), emissiveMask, emissive);
        split(i.texcoord14(), emissive2, emissiveColor);
    }
};

public struct BossButcher : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        BossButcherUvs uv = BossButcherUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uv.vertexMask;

        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos);

        // Blood: the map scrolled down and up around the bounds, the bloodiness (or the
        // material's override) to a power lifting it.
        float angle = actor::boundsAngle(px.objectPos), down = 1.0 - actor::boundsAt(px.objectPos, 2);
        float scroll = scene::time() * kButcherScroll;
        float bloodMap = sampleMap(actor::bloodStreakMap,
                                   float2(angle * kButcherStreakTiling, (down + scroll) * kButcherStreakTiling)).x *
                         sampleMap(actor::bloodStreakMap,
                                   float2(angle * kButcherStreakFine, (down - scroll) * kButcherStreakFine)).x;
        float bloodiness = mat(BloodinessOverride) >= 0.0 ? mat(BloodinessOverride) : actor::bloodiness();
        float lift = powExp2(bloodiness, mat(BloodinessPower)) - 1.0;
        float raised = saturate(saturate(bloodMap * mat(BloodinessMultiplier)) + lift) - lift;
        actor::Blood blood = actor::Blood(saturate(raised > -lift ? raised * actor::kBloodBoost : 0.0));

        // Emission: two masks, the fresnel-weighted map and the colour.
        float mask1 = mat(EmissiveMultiplier) * sampleMap(emissiveMaskMap, uv.emissiveMask).x;
        float mask2 = sampleMap(actor::emissive2Map, uv.emissive2).x * mat(EmissiveMultiplier2);
        float mask = mat(EmissiveBlendMode) == MaskBlend.Multiply ? mask1 * mask2 : mask1 + mask2;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(px.objectPos) :
                         uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         sampleMap(actor::emissiveColorMap, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

        // Albedo: toward the emissive colour, then the blood's red, the flash, the vertex
        // colour, wetness and frost.
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 color = lerp(albedoMap.xyz, emColor, emLerp);
        color = float3(lerp(color.x, actor::kBloodRed, blood.cover), color.y - blood.cover * color.y, color.z -
                       blood.cover * color.z);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        color = frost.albedo(color * wet.darkening(metalness));
        float3 highlight = actor::highlight(px.gDotV);
        float3 frostViewNormal = mul(frostNormal, px.tbn);
        actor::Rim rim = actor::Rim(px.glow(frostViewNormal));
        float roughWet = blood.roughness(sampleMap(roughness, px.uv0.xy).x) * wet.smoothing(metalness);
        float emTerm = (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = rim.over(actor::darkenAndHighlight(color, death, highlight));
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = frostViewNormal;
        s.emission = actor::emitted(highlight, emTerm + hit.emission()) + rim.glow;
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
