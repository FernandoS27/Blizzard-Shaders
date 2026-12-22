// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The spirit realm's colour pass (pass 1 of `X1_SpiritRealm` and `X1_SpiritRealm_Tainted`), over
// the depth their pass 0 lays (graphs/vfx/actor_transparent.slang's VfxLitFrontSpirit and
// VfxLitFrontGhost). A veil wrapped around the bounds' axis scrolls over the actor: it runs the
// colour along a gradient, lights its silhouette and shapes its alpha, which the dissolve and the
// scene's depth then eat. The game's own overlays (the hit flash, the rim glow, wetness, death,
// the highlight) lie over that colour as they do on an opaque monster.

#include "prelude.slangh"

__include "graphs/actor/companion/pet_ruler";
__include "graphs/vfx/actor_transparent";

namespace diablo4::spiritrealm
{
/// How often the distortion repeats: this many times a metre of the bounds.
static const float kDistortionTiling = 10.0;
/// The most the distortion moves the normal map, at the vertex fresnel's rim.
static const float kNormalDistortion = 0.02;
/// The exposure the colour is divided by is at least this.
static const float kMinExposure = 0.0001;
/// The taint: its dark, and how far its mask, cubed, takes it toward its light.
static const float3 kTaintDark = float3(0.005522, 0.000005, 0.010398);
static const float3 kTaintSpan = float3(0.01488675, 0.0041377502, 0.028033499);
static const float kTaintPower = 3.0;
/// The smoke: how fast it drifts, how far its own noise throws it, and how much of the gradient
/// it lets over the taint.
static const float kSmokeDrift = -0.2;
static const float kSmokeThrow = 0.15;
static const float kSmokeCover = 0.375;
/// The tainted alpha rises to whole over its first fifth.
static const float kTaintedAlphaScale = 5.0;

/// What both spirits read of the actor before their colours part.
struct Spirit
{
    float3 viewNormal;
    /// The veil at this pixel, and the vertex's fresnel.
    float veil, rim;
    /// The highlight (its colour by its fresnel) and the death darkening.
    float3 highlight;
    float death;
    /// The rim glow, and the hit flash.
    float glow;
    actor::HitFlash hit;
    /// The silhouette's light, or the veil's where brighter.
    float edge;

    __init(Interpolants i, float vertexRim, float2 normalUv)
    {
        float3 extent;
        float3 at = rulerCylinderFrame(ObjectLayout.objectPos(i).xyz, extent);
        float2 around = float2(angleTurns(toSigned(at.y), toSigned(at.x)), 1.0 - at.z);
        rim = vertexRim;
        float2 tiled = float2((ceil(max(extent.x, extent.y)) * kDistortionTiling) * around.x,
                              (extent.z * kDistortionTiling) * around.y);
        float2 distortion = sampleMap(vfx::spiritDistortionMap, tiled).xy;
        viewNormal = tangentToView(unpackNormal(sampleMap(normal, distortion * (rim * kNormalDistortion) + normalUv).xy), i);
        veil = sampleMap(vfx::spiritVeilMap, scene::time() * kVfxLitSpiritScroll + around).x;

        float3 v = normalize(-i.viewPosition());
        hit = actor::HitFlash(actor::hitFlashFresnel(viewNormal, i.viewNormal(), v), i.viewPosition());
        glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(ObjectLayout.objectPos(i)));
        v = normalize(v);
        highlight = actor::highlight(dot(v, normalize(i.viewNormal())));
        edge = saturate(max(powExp2(1.0 - abs(dot(v, normalize(viewNormal))), 0.5), veil));
        death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
    }

    /// The colour along the gradient: the tone map's step, moved by the fresnel and the veil.
    float3 tone(float2 uv)
    {
        float along = veil + (sampleMap(vfx::spiritToneMap, uv).x + rim);
        return sampleMap(vfx::gradientMap, float2(along, along)).xyz;
    }

    /// @p color under the override colour (by the rim glow) and the hit flash.
    float3 flashed(float3 color) { return hit.over(actor::Rim(glow).over(color)); }

    /// @p color wet, darkened by death and highlighted.
    float3 settled(float3 color)
    {
        return actor::darkenAndHighlight(color * (1.0 - actor::wetness() * actor::kWetDarkening), death, highlight);
    }

    /// The alpha: the draw's @p fade by the veil, the albedo's alpha and the soft depth, less what
    /// the dissolve (its noise @p noise) eats, floored by Spirit Alpha Min.
    float alpha(Interpolants i, float fade, float albedoAlpha, float noise)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float shown = (((fade * kVfxLitSpiritVertexWeight) * (veil + rim)) * albedoAlpha) *
                      forward::softFade(gap, mat(GhostSoftAlpha));
        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * vfxBlendSoftness(gap), noise);
        return saturate((saturate(shown) * dissolve) * (1.0 - mat(SpiritAlphaMin)) + mat(SpiritAlphaMin));
    }
};
} // namespace diablo4::spiritrealm

/// The spirit realm's interpolants: the transforms' pairs from TEXCOORD11, and the vertex's
/// fresnel, which follows them.
struct VfxSpiritRealmLayout
{
    [ForceInline] static float2 pair(Interpolants i, int j) { return vfxPackedPair(i, 11, j); }
    [ForceInline] static float2 albedo(Interpolants i) { return pair(i, 0); }
    [ForceInline] static float2 normal(Interpolants i) { return pair(i, 1); }
    [ForceInline] static float2 dissolve(Interpolants i) { return pair(i, 2); }
    [ForceInline] static float rim(Interpolants i) { return i.texcoord13().x; }
    [ForceInline] static float2 smoke(Interpolants i) { return pair(i, 2); }
    [ForceInline] static float2 taint(Interpolants i) { return pair(i, 3); }
    [ForceInline] static float2 taintedDissolve(Interpolants i) { return pair(i, 4); }
    [ForceInline] static float taintedRim(Interpolants i) { return i.texcoord14().x; }
};

/// `X1_SpiritRealm`: the gradient's colour alone, glowing at its edge.
public struct VfxSpiritRealm : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 normalUv = VfxSpiritRealmLayout.normal(i);
        spiritrealm::Spirit s = spiritrealm::Spirit(i, VfxSpiritRealmLayout.rim(i), normalUv);
        float exposure = 1.0 / max(viewExposure(), spiritrealm::kMinExposure);
        float3 color = s.settled(s.flashed(exposure * s.tone(normalUv)));
        float emission = actor::emitted(s.highlight, (s.hit.emission() + s.glow) + s.edge);

        float noise = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, VfxSpiritRealmLayout.dissolve(i)).x;
        float albedoAlpha = sampleMap(albedo, VfxSpiritRealmLayout.albedo(i)).w;
        float alpha = s.alpha(i, i.color0().x, albedoAlpha, noise);
        color = (emission * color) * scene::emissionScale() + color;
        return float4(VfxBlendFogPlain.apply(i, color), albedoAlpha * alpha);
    }
};

/// `X1_SpiritRealm_Tainted`: a dark taint, over which a drifting smoke lets the gradient. The
/// vertex colour tints what the overlays have settled, and they settle it again, their highlight
/// counted twice in the glow with it.
public struct VfxSpiritRealmTainted : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 normalUv = VfxSpiritRealmLayout.normal(i);
        spiritrealm::Spirit s = spiritrealm::Spirit(i, VfxSpiritRealmLayout.taintedRim(i), normalUv);
        float2 smokeUv = VfxSpiritRealmLayout.smoke(i);
        float2 thrown = sampleMap(vfx::spiritDistortionMap, smokeUv).xy + scene::time() * spiritrealm::kSmokeDrift;
        float smoke = sampleMap(vfx::spiritSmokeMap, thrown * spiritrealm::kSmokeThrow + smokeUv).x;
        float mask = clamp(powExp2(sampleMap(vfx::spiritTaintMap, VfxSpiritRealmLayout.taint(i)).x, spiritrealm::kTaintPower), 0.0, 1.0);

        float exposure = 1.0 / max(viewExposure(), spiritrealm::kMinExposure);
        float3 taint = mask * spiritrealm::kTaintSpan + spiritrealm::kTaintDark;
        float3 color = (exposure * (s.tone(normalUv) - taint)) * saturate(smoke * spiritrealm::kSmokeCover) + exposure * taint;
        color = s.settled(actor::vertexColorTinted(s.settled(s.flashed(color)), i));
        float glow = (s.hit.emission() + s.glow) + (s.edge * smoke) * mat(EmissiveMultiplier);
        float emission = actor::emitted(s.highlight, actor::emitted(s.highlight, glow));

        float noise = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, VfxSpiritRealmLayout.taintedDissolve(i)).x;
        float albedoAlpha = sampleMap(albedo, VfxSpiritRealmLayout.albedo(i)).w;
        float alpha = saturate(s.alpha(i, i.color1().x, albedoAlpha, noise) * spiritrealm::kTaintedAlphaScale);
        color = (emission * color) * scene::emissionScale() + color;
        return float4(VfxBlendFogPlain.apply(i, color), albedoAlpha * alpha);
    }
};
