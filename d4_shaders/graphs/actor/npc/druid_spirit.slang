// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// A druid's spirit drawn forward (V5 round 3, fork C), `npc_druid_rep_spirit`: a green glow
// from a scrolling noise, darkened when wet and by death, under the selection highlight, its
// rim glowing; dithered by the draw's fade and softened against the scene. Its fresnel is the
// ghosts' (graphs/actor/monster/ghost.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/actor/monster/ghost";

/// Where the spirit's vertex program leaves its UV sets.
public struct ActorDruidSpiritLayout
{
    [ForceInline] public static float2 noiseUv(Interpolants i) { return i.texcoord12().xy; }
    [ForceInline] public static float2 normalUv(Interpolants i) { return i.texcoord12().zw; }
    [ForceInline] public static float2 metalUv(Interpolants i) { return i.texcoord11().xy; }
    [ForceInline] public static float2 albedoUv(Interpolants i) { return i.texcoord11().zw; }
    [ForceInline] public static float2 emissiveUv(Interpolants i) { return i.texcoord13().xy; }
};

/// The spirit's colour at full noise.
static const float3 kDruidSpiritColor = float3(0.124741, 0.183549, 0.026549);
/// The noise's scroll along V, per second.
static const float kDruidSpiritScroll = 0.05;
/// The rim: 1 - the fresnel (to 0.3) by 1.2, its glow by 12.
static const float kDruidSpiritRimPower = 0.3;
static const float kDruidSpiritRimScale = 1.2;
static const float kDruidSpiritRimGlow = 12.0;
/// How much the metal map keeps the wet darkening off, and the darkening.
static const float kDruidSpiritMetalShare = 0.3;
static const float kDruidSpiritWetDarken = -0.65;
static const float kDruidSpiritAlphaScale = 0.75;
static const float kDruidSpiritFadeShare = 0.95;
/// The soft edge over the depth gap: 1 / 0.33.
static const float kDruidSpiritSoftness = 3.030303;

/// `npc_druid_rep_spirit`: kDruidSpiritColor by the noise's (`43`, scrolling) square, by the
/// vertex's colour lerped by Vertex Color Influence; darkened when wet (less where the metal
/// map is), darkened by death and highlighted twice; glowing by the emissive mask plus the rim
/// and the highlight's brightness. Alpha: 1 - the plain fresnel's half, by the albedo's, the
/// spirit's alpha and fade and the soft edge; cut by the fade's dither.
public struct ActorDruidSpirit : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 tangentNormal = unpackNormal(sampleMap(normal, ActorDruidSpiritLayout.normalUv(i)).xy);
        float2 scroll = ActorDruidSpiritLayout.noiseUv(i);
        float noise = sampleMap(actor::noiseColorMap, float2(scroll.x * 2.0, (scene::time() * kDruidSpiritScroll + scroll.y) * 2.0)).x;
        float rim = 1.0 - saturate(ghost::facing(i, tangentNormal, kDruidSpiritRimPower) * kDruidSpiritRimScale);
        float bare = saturate(1.0 - sampleMap(metal, ActorDruidSpiritLayout.metalUv(i)).x * kDruidSpiritMetalShare);
        float3 color = saturate((noise * noise) * 2.0) * kDruidSpiritColor;
        float3 tint = (i.color0().xyz - 1.0) * mat(VertexColorInfluence) + 1.0;
        color = matOn(UseVertexColor) ? tint * color : color;
        color = color * ((bare * kDruidSpiritWetDarken) * actor::wetness() + 1.0);

        float3 v = normalize(normalize(-i.viewPosition()));
        float3 highlight = actor::highlight(dot(v, normalize(i.viewNormal())));
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 lit = actor::highlighted(actor::darkenAndHighlight(color, death, highlight), highlight);
        float exposure = viewExposure();
        float highlightGlow = lumaRec709(highlight);
        float mask = sampleMap(emissiveMaskMap, ActorDruidSpiritLayout.emissiveUv(i)).x;
        float glow = mad(highlightGlow, mat(ChrHighlightFresnelEmissiveMul), mask + rim * kDruidSpiritRimGlow) / exposure;
        glow = mad(highlightGlow, mat(ChrHighlightFresnelEmissiveMul), glow) * mat(EmissiveMultiplier);
        float3 compensated = matOn(ExposureCompensationEnabled) ? lit / exposure : lit;
        float3 emitted = (compensated * (glow * mat(RemotePlayerAlphaFadeValue))) * scene::emissionScale() + compensated;

        float edge = saturate(ghost::facing(i, tangentNormal, 1.0) * 0.5);
        float soft = saturate(forward::depthGap(i.viewPosition().z, i.position().xy) * kDruidSpiritSoftness);
        float alpha = (((((1.0 - edge) * kDruidSpiritAlphaScale) * sampleMap(albedo, ActorDruidSpiritLayout.albedoUv(i)).w) *
                        actor::spiritAlpha()) * (1.0 - actor::spiritFade() * kDruidSpiritFadeShare)) * soft;
        portableClip(i.fade() >= ditherThreshold(i.position().xy) ? 1.0 : -1.0);
        return float4(VfxBlendFogPlain.apply(i, emitted), alpha);
    }
};
