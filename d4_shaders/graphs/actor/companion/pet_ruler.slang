// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The spiritborn ruler pet (`pet_spiritborn_ruler_dissolve`): the monster skin with a
// hostile player's tint, a veil of two scrolling noises over it, and a transition from
// ethereal to physical along an axis that, with the alpha dissolve, dithers it away.

#include "prelude.slangh"

/// The veil: its distortion's scroll and tiling (u, v), the noises' spread and tilings,
/// their scroll.
static const float kVeilScroll = 0.1;
static const float kVeilDistortU = 1.34;
static const float kVeilTilingU = 1.71;
static const float kVeilSpread = 0.2;
static const float kVeilHalf = 0.1;
static const float kVeilTilingV = 1.65;
static const float kVeilScrollV = 0.31;
static const float kVeilTiling2U = 1.09;
static const float kVeilTiling2V = 1.13;

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal in 14's
/// zw, the translucency and the emissive map in 15, the emissive colour and the veil's
/// mask in 16.
public struct PetLayoutRuler : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.albedo);
        split(i.texcoord13(), u.subsurface, u.maps.ao);
        u.maps.normal = i.texcoord14().zw;
        split(i.texcoord15(), u.translucency, u.maps.emissive);
        u.maps.emissiveColor = i.texcoord16().xy;
        return u;
    }
};

/// The position in the bounds, turned to the cylinder's axis as heroCylinderUv turns it,
/// 0..1 per axis; @p extent, the bounds' extent on those axes.
float3 rulerCylinderFrame(float3 obj, out float3 extent)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 lo = actor::boundsMin().xyz, hi = actor::boundsMax().xyz, q = obj;
    if (dir == CylinderAxis.Y)
    {
        q = obj.zxy;
        lo = lo.zxy;
        hi = hi.zxy;
    }
    else if (dir == CylinderAxis.X)
    {
        q = obj.yzx;
        lo = lo.yzx;
        hi = hi.yzx;
    }
    q = matOn(InvertCylindricalUVs) ? -q : q;
    extent = hi - lo;
    return (q - lo) / extent;
}

float rulerBoundsAxis(float4 bounds, float axis)
{
    return axis == BoundsAxis.X ? bounds.x
         : axis == BoundsAxis.Y ? bounds.y
         : axis == BoundsAxis.Z ? bounds.z
         : 0.0;
}

struct PetRulerUvs
{
    float dissolve, vertexMask;
    float2 veilDistortion, fade;
    [ForceInline] __init(Interpolants i)
    {
        dissolve = i.texcoord3().x;
        vertexMask = i.texcoord11().z;
        veilDistortion = i.texcoord16().zw;
        fade = i.texcoord18().xy;
    }
};

public struct PetRuler : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        PetRulerUvs uvs = PetRulerUvs(i);
        MonsterUvs uv = PetLayoutRuler.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;
        float2 fade = uvs.fade;

        float3 extent;
        float3 frame = rulerCylinderFrame(px.objectPos.xyz, extent);
        float2 cyl = float2(angleTurns(toSigned(frame.y), toSigned(frame.x)), 1.0 - frame.z);
        float veilSet = mat(RulerVeilUVSet);
        float2 veilUv = veilSet == VeilUv.First ? px.uv0.xy : veilSet == VeilUv.Second ? px.uv0.zw :
                        veilSet == VeilUv.BoundsCylinder ?
                        float2(cyl.x * ceil(max(extent.x, extent.y)), cyl.y * extent.z) : float2(0.0, 0.0);

        float3 n = unpackNormal(sampleMap(normal, uv.maps.normal).xy);
        float3 viewNormal = mul(n, px.tbn);

        // The veil: two noises pushed by a scrolling distortion, screened together, masked.
        float time = scene::time();
        float2 dist = sampleMapWith(actor::veilDistortionMap, dissolveSampler,
                                    float2(time * kVeilScroll + veilUv.x * kVeilDistortU,
                                                                   veilUv.y * kVeilTilingU - time * kVeilScroll)).xy;
        float noiseA = sampleMap(actor::veilNoiseMap,
                                 float2((veilUv.x * kVeilTilingU - kVeilHalf) + (time + dist.x) * kVeilSpread,
                                               ((dist.y * kVeilSpread - kVeilHalf) + veilUv.y * kVeilTilingV) +
                                                   time * kVeilScrollV)).x;
        float noiseB = sampleMap(actor::veilNoiseMap,
                                 float2(((dist.x * kVeilSpread - kVeilHalf) + veilUv.x * kVeilTiling2U) -
                                                   time * kVeilSpread,
                                               (veilUv.y * kVeilTiling2V - kVeilHalf) + (time + dist.y) *
                                                   kVeilSpread)).x;
        float veilTex = (1.0 - noiseB) * noiseA + noiseB;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float mask = sampleMap(emissiveMaskMap, uvEm).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);
        float emissive = em.term();

        // The veil's fresnel, its noise sharpened by it, and its weight off the radial fade.
        float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
        float veilFresnel =
            saturate(powExp2((1.0 - px.gDotV) - (abs(px.gDotV) - px.gDotV) * doubleSided, mat(RulerVeilFresnelPower)));
        float veilNoise = powExp2(sampleMap(actor::veilDistortionMap, uvs.veilDistortion).x *
                                  powExp2(veilTex, mat(RulerVeilTexturePower)),
                                  (mat(RulerVeilNoiseFresnelInfluence) *
                                   (mat(RulerVeilFresnelScalar) * (1.0 - veilFresnel) - 1.0) + 1.0));
        float2 centred = frame.xy - 0.5;
        float radial = saturate(((1.0 - sqrt(centred.y * centred.y + centred.x * centred.x)) * fade.x - 0.5) * 2.0);
        float veil = saturate(((veilNoise * veilFresnel) * (1.0 - smoothCurve(radial))) * mat(RulerVeilAlpha));
        float3 veilColor = lerp(mat(RulerVeilPrimaryColor).xyz, mat(RulerVeilSecondaryColor).xyz,
                                powExp2(veilNoise, mat(RulerVeilSecondaryColorPower)));

        // A hostile player's tint: by the emission and a rim.
        float rim = 1.0 - abs(px.gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + mat(PvPEmissiveTintFactor) * emissive) * actor::pvpTint();

        actor::HitFlash hit = px.hit(viewNormal);
        float metalness = sampleMap(metal, uv.maps.metal).x;
        float height = actor::boundsHeight(px.objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the
        // subsurface.
        float subsurface = sampleMap(subsurfaceMaskMap, uv.subsurface).x;
        actor::Frost frost =
            actor::Frost((actor::frostCoverFlat(vertexMask, px.objectPos, px.uv0.xy) * (1.0 - subsurface)) *
                         actor::surfaceState().y);

        float3 color = em.over(sampleMap(albedo, uv.maps.albedo).xyz);
        color = actor::pvpTinted(color, pvp);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = hit.over(color);
        color = lerp(color, veilColor, veil);
        color = color * wet.darkening(metalness);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        // The transition: along the axis (or against it), pushed by a noise around the
        // cylinder, softened; with the alpha dissolve it dithers the pet away.
        float axis = mat(RulerTransitionDissolveAxis);
        float lo = rulerBoundsAxis(actor::boundsMin(), axis);
        float along = (rulerBoundsAxis(px.objectPos, axis) - lo) / (rulerBoundsAxis(actor::boundsMax(), axis) - lo);
        along = matOn(InvertRulerTransition) ? 1.0 - along : along;
        float pushed = saturate(along + mat(RulerTransitionNoiseContribution) *
                                            toSigned(sampleMap(actor::rulerNoiseMap,
                                                               matTexTransform(D4_MATTEX_RULER_NOISE, cyl)).x));
        float physical = saturate((1.0 - mat(RulerEtherealToPhysical) * 2.0) + pushed);
        float soft = saturate((physical - (1.0 - mat(RulerTransitionMaskSoftness)) * 0.5) /
                              mat(RulerTransitionMaskSoftness));
        float2 uvDissolve = (mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? px.uv0.zw : px.uv0.xy) +
                            float2(mat(DissolveMaskUVOffsetX), mat(DissolveMaskUVOffsetY));
        float dissolveMap = saturate(powExp2(sampleMapWith(actor::dissolveSwipeMap, dissolveSampler,
                                                            matTexTransform(D4_MATTEX_RULER_DISSOLVE, uvDissolve)).x,
                                                                mat(AlphaDissolvePowerMax)));
        float dissolve = saturate(mat(AlphaDissolveHarshness) *
                                  (((mat(AlphaDissolve) * uvs.dissolve) * (1.0 / mat(AlphaDissolveHarshness) + 1.0) -
                                    1.0) +
                                   dissolveMap));
        float kept = ((1.0 - smoothCurve(soft)) * fade.y) * dissolve;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = sampleMap(roughness, px.uv0.xy).x * wet.smoothing(metalness);
        s.metal = frost.metal(metalness);
        s.ao = sampleMap(ao, uv.maps.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight,
                                    mad(veil, mat(RulerVeilEmissiveIntensity) * veilNoise,
                                        ((glow + emissive) + (actor::pvpTint() * rim2) * mat(PvPGlowIntensity)) +
                                        hit.emission()));
        s.visible = true;
        s.alpha = (kept >= ditherThreshold(i.position().xy) ? 1.0 : 0.0) * sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
