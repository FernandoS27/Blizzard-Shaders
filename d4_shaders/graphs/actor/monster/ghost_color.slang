// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The ghosts' colour, laid over the depth of their first pass (graphs/actor/monster/ghost.slang,
// whose fresnels and noises these repeat). Two looks: the ramped ghosts' (`monster_ghost2`,
// `monster_ghost_hollowSwipe`), three colours along the fresnel, and the faded ghosts'
// (`monster_ghost`, `mount_ghost`, `item_ghost`, `scene_fwd_emis_ghost`), Ghost Color thinned by it;
// `mount_ghost_armor` has its own. Fronts on graphs/vfx/actor_transparent.slang's
// VfxActorTransparent, lit by ActorGhostLight, or where they reflect the probes too by
// VfxLitDimmedRoughGlowing or VfxLitDimmedDielectric. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/actor/monster/ghost";
__include "graphs/vfx/actor_extruded_glow";
__include "graphs/vfx/actor_transparent";
__include "graphs/vfx/actor_transparent_folded";

#ifndef D4_VFX_PAIR_emissiveColor
#define D4_VFX_PAIR_emissiveColor 0
#endif
#ifndef D4_VFX_PAIR_innerNormal
#define D4_VFX_PAIR_innerNormal 0
#endif

/// The ghosts' light: the simple light, dimmed by the dimming lights, under the per-pixel
/// light's filtered shadows.
public struct ActorGhostLight : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, 0.0, 1.0);
        return simplelight::shadeDimmedGlowing(P, N, s.albedo, s.emission, pixellight::shadows(px));
    }
};

namespace diablo4::ghost
{
/// The sharpness of a ghost's soft edge where the material does not say: over this depth.
static const float kFixedSoftDistance = 0.001;

/// A ghost's pixel: what an actor graph reads of it, and its mapped normal in the view (not
/// unit) with its facing toward the camera.
public struct Look
{
    public actor::Pixel px;
    public float3 viewNormal;
    public float nDotV;

    [ForceInline] public __init(Interpolants i, float3 tangentNormal)
    {
        px = actor::Pixel(i);
        viewNormal = tangentToView(tangentNormal, i);
        nDotV = dot(px.viewVec, normalize(viewNormal));
    }

    /// The material fresnel of the mapped normal, by @p power and @p slope.
    [ForceInline] public float fresnel(float power, float slope)
    {
        return actor::fresnel(nDotV, mat(FresnelDoubleSided), power, slope);
    }

    /// How far the mapped normal turns from the camera, either way, to Ghost Emissive Fresnel Power.
    [ForceInline] public float rim() { return saturate(powExp2(1.0 - abs(nDotV), mat(GhostEmissiveFresnelPower))); }

    /// The emissive maps' share over the ghost's glow @p mask.
    [ForceInline] public actor::Emissive emissive(Interpolants i, float mask)
    {
        return actor::Emissive(mask, px, vfxPair(i, D4_VFX_PAIR_emissive), vfxPair(i, D4_VFX_PAIR_emissiveColor));
    }
};

/// How much of the ghost stands before the scene, over depth @p distance.
[ForceInline] public float softEdge(Interpolants i, float distance)
{
    return forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), distance);
}

/// What Alpha Dissolve leaves where the dissolve map holds @p threshold.
[ForceInline] public float dissolveCut(float threshold) { return saturate(toSigned(mat(AlphaDissolve)) + threshold); }

/// A lit ghost in @p tint, glowing by @p emission.
[ForceInline] public VfxLitSurface surface(float3 tint, float3 viewNormal, float emission, float alpha)
{
    VfxLitSurface s;
    s.albedo = saturate(tint);
    s.normal = viewNormal;
    s.roughness = 1.0;
    s.metal = 0.0;
    s.ao = 1.0;
    s.emission = float3(emission, emission, emission);
    s.alpha = alpha;
    return s;
}

/// The colour ramp at @p along the fresnel: Ramp Color Low through Ghost Color (at Ramp Color Mid
/// Pos) to Ramp Color Hi.
[ForceInline] public float4 ramp(float along)
{
    float mid = mat(RampColorMidPos);
    float4 high = (mat(RampColorHi) - mat(GhostColor)) * ((along - mid) / (1.0 - mid)) + mat(GhostColor);
    float4 low = (mat(GhostColor) - mat(RampColorLow)) * (along / mid) + mat(RampColorLow);
    return along >= mid ? high : low;
}

/// What the vertex's dissolve leaves over the dissolve map @p threshold, its edge as sharp as
/// Alpha Dissolve Harshness.
[ForceInline] public float vertexDissolve(Interpolants i, float threshold)
{
    float harshness = mat(AlphaDissolveHarshness);
    float amount = (1.0 / harshness + 1.0) * VfxLayout.dissolveAmount(i) - 1.0;
    return saturate(harshness * (amount + saturate(powExp2(threshold, mat(AlphaDissolvePowerMax)))));
}

/// A ramped ghost's alpha: the ramp's own @p rampAlpha by the vertex's red and dissolve, the opacity
/// map, the soft edge, Alpha Dissolve's cut and the noise's @p fade; the dissolve map through
/// @p dissolveMapSampler.
[ForceInline] public float rampedAlpha(Interpolants i, float rampAlpha, float fade, SamplerState dissolveMapSampler)
{
    float threshold = sampleMapWith(vfx::dissolveMap, dissolveMapSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x;
    float mask = sampleMap(actor::opacityMap, vfxPair(i, D4_VFX_PAIR_mask)).x;
    float body = ((rampAlpha * i.color0().x) * vertexDissolve(i, threshold)) * mask;
    float alpha = (body * softEdge(i, mat(GhostSoftAlpha))) * dissolveCut(threshold);
    return saturate((alpha * fade) * mat(GhostAlphaScalar));
}

/// The faded ghosts' look: Ghost Color by the normal map's z, half as bright where the alpha
/// fresnel takes the ghost away.
public struct Faded
{
    public Look look;
    public float left;
    public float3 tint;

    [ForceInline] public __init(Interpolants i)
    {
        float3 tangentNormal = unpackNormal(sampleMap(normal, vfxPair(i, D4_VFX_PAIR_normal)).xy);
        look = Look(i, tangentNormal);
        float thinned = look.fresnel(mat(GhostAlphaFresnelPower), kGhostAlphaFresnelScale);
        left = 1.0 - thinned;
        tint = ((left + thinned * 0.5) * tangentNormal.z) * mat(GhostColor).xyz;
    }

    /// The alpha before its soft edge: the fade's square by the vertex's red, the fresnel's
    /// share and Alpha Dissolve's cut (its map through @p dissolveMapSampler).
    [ForceInline] public float body(Interpolants i, SamplerState dissolveMapSampler)
    {
        float fade = sampleMap(actor::ghostColorFadeMap, float2(0.0, 0.0)).x;
        float cut = dissolveCut(sampleMapWith(actor::ghostDissolveMap, dissolveMapSampler, float2(0.0, 0.0)).x);
        return (((fade * fade) * i.color0().x) * saturate(left)) * cut;
    }

    /// The alpha of @p body over soft edge @p soft.
    [ForceInline] public float alpha(float body, float soft)
    {
        return saturate((body * exp2(log2(soft))) * mat(GhostAlphaScalar));
    }
};
} // namespace diablo4::ghost

/// `monster_ghost2`: the ramp along the colour fresnel (through noise @p N), then the emissive
/// maps, the rim and the hit flash over it. It glows toward the silhouette.
public struct ActorGhostRamped<N : IActorGhostNoise> : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        ghost::Look look = ghost::Look(i, unpackNormal(sampleMap(normal, vfxPair(i, D4_VFX_PAIR_normal)).xy));
        float2 shade = N.shade(i, look.fresnel(mat(GhostColorFresnelPower), kGhostColorFresnelScale));
        float4 ramp = ghost::ramp(shade.x);

        actor::Emissive em = look.emissive(i, mat(GhostEmissiveIntensity) * look.rim());
        actor::Rim rim = actor::Rim(look.px.glow(look.viewNormal));
        actor::HitFlash hit = look.px.hit(look.viewNormal);
        float3 highlight = actor::highlight(look.px.gDotV);
        float3 tint = actor::highlighted(hit.over(rim.over(em.over(ramp.xyz))), highlight);
        float emission = actor::emitted(highlight, (em.term() + rim.glow) + hit.emission());

        return ghost::surface(tint, look.viewNormal, emission, ghost::rampedAlpha(i, ramp.w, shade.y, dissolveSampler));
    }
};

/// `monster_ghost_hollowSwipe`: ActorGhostRamped with no noise, the hollow layer (actor::hollowOver)
/// swiped in over its normal, its colour and its glow; the layer alone has a roughness. The ghost's
/// fresnels keep the normal under the layer.
public struct ActorGhostHollow : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        actor::HollowLayer layer = actor::hollowOver(actor::PixelLayout.uv0(i).xy, vfxPair(i, D4_VFX_PAIR_distortion),
                                                     passSampler3, D4_MATTEX_HOLLOW_LAYER, D4_MATTEX_HOLLOW_ALBEDO);
        float3 under = unpackNormal(sampleMap(normal, vfxPair(i, D4_VFX_PAIR_normal)).xy);
        float3 over = unpackNormal(sampleMap(actor::hollowNormalMap, matTexTransform(D4_MATTEX_HOLLOW_NORMAL, layer.uv)).xy);
        ghost::Look bare = ghost::Look(i, under);
        ghost::Look look = ghost::Look(i, lerp(under, over, layer.amount));
        float4 ramp = ghost::ramp(bare.fresnel(mat(GhostColorFresnelPower), kGhostColorFresnelScale));

        actor::Emissive em = look.emissive(i, mat(GhostEmissiveIntensity) * bare.rim());
        actor::Rim rim = actor::Rim(look.px.glow(look.viewNormal));
        actor::HitFlash hit = look.px.hit(look.viewNormal);
        float3 highlight = actor::highlight(look.px.gDotV);
        float3 tint = lerp(em.over(ramp.xyz), layer.albedo.xyz, layer.amount);
        tint = actor::highlighted(hit.over(rim.over(tint)), highlight);
        float layerGlow = sampleMap(actor::hollowEmissiveMap, matTexTransform(D4_MATTEX_HOLLOW_EMISSIVE, layer.uv)).x;
        float glow = max(lerp(em.term(), layerGlow, layer.amount), em.term());
        float emission = actor::emitted(highlight, (glow + rim.glow) + hit.emission());
        float rough = sampleMap(actor::hollowRoughnessMap, matTexTransform(D4_MATTEX_HOLLOW_ROUGHNESS, layer.uv)).x;

        VfxLitSurface s = ghost::surface(tint, look.viewNormal, 0.0, ghost::rampedAlpha(i, ramp.w, 1.0, passSampler3));
        s.roughness = saturate(rough * layer.amount);
        s.emission = s.albedo * emission;
        return s;
    }
};

/// `monster_ghost`: the emissive maps, the hit flash and the rim over the faded ghost. It glows
/// face on; the rim's glow keeps its strength under any exposure.
public struct ActorGhostFaded : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        ghost::Faded faded = ghost::Faded(i);
        ghost::Look look = faded.look;
        actor::Emissive em = look.emissive(i, mat(GhostEmissiveIntensity) * (1.0 - look.rim()));
        actor::Rim rim = actor::Rim(look.px.glow(look.viewNormal));
        actor::HitFlash hit = look.px.hit(look.viewNormal);
        float3 highlight = actor::highlight(look.px.gDotV);
        float3 tint = rim.over(actor::highlighted(hit.over(em.over(faded.tint)), highlight));
        float emission = actor::emitted(highlight, em.term() + hit.emission()) + rim.glow;
        return ghost::surface(tint, look.viewNormal, emission,
                              faded.alpha(faded.body(i, dissolveSampler), ghost::softEdge(i, mat(GhostSoftAlpha))));
    }
};

/// `mount_ghost`: the faded ghost broken by a noise around the bounds, with a hard edge against
/// the scene. It glows face on, by the mount's own share (actor::ghostGlowSteps).
public struct ActorGhostMount : IVfxLitFront
{
    static const float kGlowStep = 0.14285715; // formula: 1 / 7

    public static VfxLitSurface surface(Interpolants i)
    {
        ghost::Faded faded = ghost::Faded(i);
        ghost::Look look = faded.look;
        float3 highlight = actor::highlight(look.px.gDotV);
        float share = saturate(actor::ghostGlowSteps() * kGlowStep) + 0.5;
        float emission = actor::emitted(highlight, (share * (1.0 - look.rim())) * mat(GhostEmissiveIntensity));
        float noise = sampleMapWith(actor::noiseMap, dissolveSampler, matTexTransform(0, ghost::polarUv(i))).x;
        return ghost::surface(actor::highlighted(faded.tint, highlight), look.viewNormal, emission,
                              faded.alpha(faded.body(i, dissolveSampler) * noise, ghost::softEdge(i, ghost::kFixedSoftDistance)));
    }
};

/// `item_ghost`: the hit flash and the highlight over the faded ghost, as the item graphs lay them,
/// then a hostile player's red. It glows face on; dithered out by the vertex fade.
public struct ActorGhostItem : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        if (!fadeKept(i))
            discard;
        ghost::Faded faded = ghost::Faded(i);
        ghost::Look look = faded.look;
        actor::HitFlash hit = look.px.hit(look.viewNormal);
        float highlightFresnel = powExp2(1.0 - look.px.gDotV, actor::hitFlash().y);
        float3 tint = hit.over(faded.tint) + (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();
        float emission = ((hit.emission() + mat(GhostEmissiveIntensity) * (1.0 - look.rim())) +
                          lumaRec709(actor::highlightColor()) * highlightFresnel) / viewExposure();

        float edge = 1.0 - abs(look.px.gDotV);
        float edgeSq = edge * edge;
        float pvp = saturate(edgeSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();
        VfxLitSurface s = ghost::surface(actor::pvpTinted(tint, pvp), look.viewNormal, 0.0,
                                         faded.alpha(faded.body(i, passSampler3), ghost::softEdge(i, mat(GhostSoftAlpha))));
        s.emission = s.albedo * ((mat(PvPGlowIntensity) * edgeSq) * actor::pvpTint() + emission);
        return s;
    }
};

/// `scene_fwd_emis_ghost`: the faded ghost by Env Albedo Brightness, greyed in the Helltide. It
/// glows face on, at least by the template's faintest glow.
public struct ActorGhostScene : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        ghost::Faded faded = ghost::Faded(i);
        float3 tint = helltideDesaturate(saturate(faded.tint * mat(EnvAlbedoBrightness)));
        float glow = ditheredGlow(mat(GhostEmissiveIntensity) * (1.0 - faded.look.rim()), ditherThreshold(i.position().xy));
        VfxLitSurface s = ghost::surface(tint, faded.look.viewNormal, 0.0,
                                         faded.alpha(faded.body(i, passSampler3), ghost::softEdge(i, mat(GhostSoftAlpha))));
        s.emission = s.albedo * glow;
        return s;
    }
};

/// `mount_ghost_armor`'s cloud: how fast its cylinder turns, then its three layers' tiling (over
/// Stealth Noise Size) and drift, a second; and what the first is raised by.
static const float kGhostCloudTurn = 0.01;
static const float kGhostCloudFineTiling = 4.0;
static const float kGhostCloudFineDrift = 0.025;
static const float kGhostCloudCoarseDrift = 0.015;
static const float kGhostCloudFall = 0.1;
static const float kGhostCloudGain = 3.0;
/// The band between two fresnels where the cloud shows, how sharply it does, and its reach.
static const float kGhostBandPower = 0.8;
static const float kGhostBandBias = 3.0;
static const float kGhostCloudFloor = 0.25;
static const float kGhostCloudTop = 1.25;
static const float kGhostCloudGate = 10.0;
/// The height in the bounds the armor darkens below: where it starts, its span and its sharpness.
static const float kGhostHeightScale = 2.2;
static const float kGhostHeightStart = 0.7;
static const float kGhostHeightFall = 4.4;
static const float kGhostHeightGain = 1.5;
/// The outline: the fresnel's power by the dye mask, over its chord, and the most it glows.
static const float kGhostOutlinePower = asfloat(0x3E999999u); // 0.3, one step down
static const float kGhostOutlineMasked = 0.07;
static const float kGhostOutlineGain = 100.0;
static const float kGhostOutlineMax = 0.35;

namespace diablo4::ghost
{
/// The cloud around the armor's bounds (heroCylinderUv): a noise at two scales by a third layer
/// falling through them.
[ForceInline] public float cloud(float3 objectPos)
{
    float time = scene::time();
    float size = mat(StealthNoiseSize);
    float2 at = heroCylinderUv(objectPos);
    at.x = at.x + time * kGhostCloudTurn;
    float fine = sampleMap(actor::ghostCloudMap, at * (size * kGhostCloudFineTiling) + time * kGhostCloudFineDrift).x;
    float coarse = sampleMap(actor::ghostCloudMap, at * (size * 2.0) + time * kGhostCloudCoarseDrift).x;
    float fall = sampleMap(actor::ghostCloudFallMap, float2(at.x * size, at.y * size - time * kGhostCloudFall)).x;
    return ((fine * kGhostCloudGain) * coarse) * fall;
}

/// The armor's outline where its vertex normal faces the camera by @p facing: a thin band just
/// inside the silhouette, wider where the dye @p mask is.
[ForceInline] public float outline(float facing, float mask)
{
    float edge = 1.0 - abs(facing);
    float chord = -0.5 - powExp2(edge, 1.0) * 0.5;
    float curve = powExp2(edge, mask * kGhostOutlineMasked + kGhostOutlinePower);
    return clamp((chord + curve) * kGhostOutlineGain, 0.0, kGhostOutlineMax);
}

/// How bright the armor is at @p height in the bounds, as much as Ghost Height Variation says.
[ForceInline] public float heightShade(float height)
{
    float rise = (height * kGhostHeightScale - kGhostHeightStart) / (kGhostHeightFall - height * kGhostHeightFall);
    return (saturate(rise * kGhostHeightGain) - 1.0) * mat(GhostHeightVariation) + 1.0;
}
} // namespace diablo4::ghost

/// `mount_ghost_armor`: Ghost Color 2 toward Ghost Color where the cloud shows in the armor's bright
/// parts, darker toward the ground, outlined by its glow (thinner by Ghost Spike). Its alpha is its
/// first pass's (ActorGhostArmorCut), before the boost.
public struct ActorGhostArmorColor : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float mask = sampleMap(worldDyeMask, vfxPair(i, D4_VFX_PAIR_mask)).x;
        float3 inner = unpackNormal(sampleMap(actor::innerNormalMap, vfxPair(i, D4_VFX_PAIR_innerNormal)).xy);
        float3 outer = unpackNormal(sampleMap(normal, vfxPair(i, D4_VFX_PAIR_normal)).xy);
        ghost::Look look = ghost::Look(i, (inner - outer) * mask + outer);
        float away = 1.0 - look.nDotV;
        float near = saturate(powExp2(away, 1.0) * 2.0);

        float band = saturate(powExp2(away, kGhostBandPower) * 2.0) - near;
        float cloud = ghost::cloud(look.px.objectPos.xyz);
        float shown = saturate((cloud - kGhostCloudFloor) +
                               ((kGhostCloudTop - cloud) * kGhostCloudGate) * (band / ((1.0 - band) * kGhostBandBias + 1.0)));
        float bright = saturate(saturate(lumaRec709(sampleMap(albedo, vfxPair(i, D4_VFX_PAIR_color)).xyz)) * kGhostCloudGate);
        float mixed = saturate((bright * shown) * mat(GhostColorScaler));

        float3 highlight = actor::highlight(look.px.gDotV);
        float3 tint = ghost::heightShade(actor::boundsAt(look.px.objectPos, 2)) *
                      lerp(mat(GhostColor2).xyz, mat(GhostColor).xyz, mixed);
        float glow = ((1.0 - mat(GhostSpike)) * 2.0 + 0.5) * ghost::outline(look.px.gDotV, mask);

        float2 thrown = toSigned(sampleMapWith(actor::distortionMap, dissolveSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xy);
        float noise = sampleMap(actor::noiseMaskMap, float2(mat(UVDistortion1UStrength) * thrown.x,
                                                            mat(UVDistortion1VStrength) * thrown.y)).x;
        float share = mask * kGhostArmorMaskScale;
        float rim = (1.0 - near) * kGhostArmorRimScale + kGhostArmorRimFloor;
        float alpha = saturate(((share - kGhostArmorDrop) + rim * (kGhostArmorRimTop - share)) + noise * kGhostArmorNoiseScale);
        // The game lights the armor by the tangent-space normal itself.
        return ghost::surface(actor::highlighted(tint, highlight), outer, actor::emitted(highlight, glow), alpha);
    }
};
