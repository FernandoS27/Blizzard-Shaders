// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' surface variants past the top 30 (`hero_opaque_iridescent` and the
// others): the hero surface as the cloth lays it out, the override colour also on
// the rim before the hit flash, then a finish on the albedo.

#include "prelude.slangh"
/// The interpolants this file's graphs read, by the map or value each feeds.
struct SurfaceUvs
{
    [ForceInline] static float2 flow(Interpolants i) { return i.texcoord15().xy; }
    [ForceInline] static float2 iridescenceMask(Interpolants i) { return i.texcoord17().xy; }
    [ForceInline] static float2 noise1(Interpolants i) { return i.texcoord12().zw; }
    [ForceInline] static float2 noise2(Interpolants i) { return i.texcoord13().zw; }
    [ForceInline] static float2 distortion(Interpolants i) { return i.texcoord14().zw; }
    [ForceInline] static float2 mask(Interpolants i) { return i.texcoord17().xy; }
};

/// `_emissiveFlow`: the colour map dragged along the flow map (TEXCOORD15's xy) in two
/// phases half a period apart, crossfaded; the inverse a switch.
public struct HeroEmissiveFlowing : IHeroEmissive
{
    public static float inverse() { return asSwitch(mat(FresnelInverseEmissive)); }
    public static float3 color(float2 uv, float4 obj, Interpolants i)
    {
        float phase = mat(FlowSpeed) * kFlowPhaseScale * scene::time();
        float phaseA = frac(phase), phaseB = frac(phase + 0.5);
        float2 flow = toSigned(sampleMap(flowMap, SurfaceUvs.flow(i)).xy) * (mat(FlowPower) * -kFlowPhaseScale);
        float3 colorA = sampleMap(actor::flowColorMap, float2(phaseA * flow.x + uv.x, phaseA * flow.y + uv.y)).xyz;
        float3 colorB = sampleMap(actor::flowColorMap, float2(phaseB * flow.x + uv.x, phaseB * flow.y + uv.y)).xyz;
        return lerp(colorA, colorB, abs((phaseA - 0.5) * 2.0));
    }
    public static float term(float mask, float emMap, float2 emissiveUv)
    {
        return (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);
    }
    public static float3 lay(float3 base, float3 emColor, float emLerp) { return lerp(base, emColor, emLerp); }
};

/// `_iridescent`: a band of a fresnel (on the normal leant toward the vertex normal)
/// turns the albedo's hue and caps its saturation, where its mask (TEXCOORD17) and the
/// metal allow; a grey dyed pixel takes the grey dye's saturation first.
public struct HeroIridescence : IHeroFinish
{
    public static void finish(inout actor::Surface s, float3 overlaid, HeroFinishIn inputs, Interpolants i)
    {
        float power = mat(IridescentFresnelPower);
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        power = actor::iridescentPower(power, inverse);
        float3 leant = (inputs.geomNormal - inputs.viewNormal) * mat(FresnelVertexNormalInfluence) + inputs.viewNormal;
        float fresnel = saturate(powExp2(1.0 - dot(inputs.viewVec, normalize(leant)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = smoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = smoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float band = (hi - lo) * mat(IridescentFresnelSlope);

        float3 hsv = rgbToHsv(overlaid);
        float grey = ceil(sampleMap(dyeMaskMap, inputs.dyeMaskUv).x) * (1.0 - ceil(hsv.y));
        float greySat =
            (grey * band) * (mat(GrayscaleDyeSaturationMultiplier) * mat(IridescentMaximumSaturation) - hsv.y) + hsv.y;
        float3 hsvGreyed = rgbToHsv(hsvToRgb(float3(hsv.x, greySat, hsv.z)));
        float shift = mat(IridescenceIntensity) * band;
        float cappedSat = (min(max(hsvGreyed.y, 0.0), mat(IridescentMaximumSaturation)) - hsvGreyed.y) * shift +
                          hsvGreyed.y;
        float3 irid = hsvToRgb(float3(frac(hsvGreyed.x + shift), cappedSat, hsvGreyed.z));
        float iridAmount = sampleMap(actor::iridescenceMaskMap, SurfaceUvs.iridescenceMask(i)).x *
                           ((s.metal - 1.0) * mat(IridescentMetalFactor) + 1.0);
        s.albedo = lerp(overlaid, irid, iridAmount);
    }
};

namespace diablo4::actor
{

} // namespace diablo4::actor

/// HeroParallax's places.
struct HeroParallaxUvs
{
    [ForceInline] static HeroUvs read(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        uv.maps.metal = i.texcoord12().xy;
        uv.maps.albedo = i.texcoord13().xy;
        uv.maps.normal = i.texcoord14().xy;
        uv.maps.emissive = i.texcoord15().xy;
        uv.maps.emissiveColor = i.texcoord16().xy;
        uv.maps.ao = i.texcoord17().zw;
        split(i.texcoord18(), uv.detail1, uv.detail2);
        split(i.texcoord19(), uv.dyeMask, uv.detail3);
        return uv;
    }
};

/// `_parallax_iridescent`: metal and albedo on 12 and 13, AO on 17's zw and the normal on
/// 14; the detail sets on 18 and 19 (the dye mask on 19's xy); the emissive maps on 15 and 16.
public struct HeroParallax : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i) { return HeroParallaxUvs.read(i); }
};

/// HeroFlowOpaque's places.
struct HeroFlowOpaqueUvs
{
    [ForceInline] static HeroUvs read(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        uv.frostMask = i.texcoord10().z;
        split(i.texcoord11(), uv.maps.metal, uv.maps.ao);
        split(i.texcoord12(), uv.maps.albedo, uv.maps.normal);
        split(i.texcoord13(), uv.detail1, uv.detail2);
        split(i.texcoord14(), uv.detail3, uv.dyeMask);
        uv.maps.emissive = i.texcoord15().zw;
        split(i.texcoord16(), uv.emissiveDistortion, uv.maps.emissiveColor);
        return uv;
    }
};

/// `hero_opaque_emissiveFlow`: metal and AO on 11, albedo and the normal on 12, the
/// detail sets on 13 and 14 (the dye mask on 14's zw), the emissive map on 15's zw and its
/// colour on 16's zw; the mask distorted by 16's xy; frost on 10's z.
public struct HeroFlowOpaque : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i) { return HeroFlowOpaqueUvs.read(i); }
    public override static float2 emissiveMaskUv(float4 uv0, HeroUvs uv)
    {
        return mat(EmissiveDistortion) * toSigned(sampleMap(actor::emissiveDistortionMap, uv.emissiveDistortion).xy) +
            uv0.xy;
    }
};

/// `_parallax_iridescent`: a second, emissive layer where the mask (TEXCOORD17) passes a
/// half: two bump-offset reads of a pattern and the albedo's peak, or a distorted
/// alpha noise; and, past a quarter, a gradient ramp read by a noisy fresnel that tints
/// the albedo by the layer's colour.
public struct HeroParallaxIridescence : IHeroFinish
{
    public static void finish(inout actor::Surface s, float3 overlaid, HeroFinishIn inputs, Interpolants i)
    {
        actor::parallaxIridescence(s, overlaid, inputs.viewVec, inputs.viewNormal, inputs.unitViewNormal,
                                   SurfaceUvs.distortion(i),
                              SurfaceUvs.noise1(i), SurfaceUvs.noise2(i), SurfaceUvs.mask(i), i);
    }
};

/// The hero surface laid out as the cloth's, its emission by @p E, then finished by @p X.
public struct HeroSurface<D : IHeroDissolve, L : IHeroVariant, E : IHeroEmissive, X : IHeroFinish> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        HeroUvs uv = L.uvs(i);
        float vertexMask = uv.frostMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidLastStepwise(unpackNormal(sampleMap(normal, uv.maps.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float nDotV = dot(px.viewVec, normalize(viewNormal));

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = L.emissiveMaskUv(px.uv0, uv);
        float emMask = sampleMap(emissiveMaskMap, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float emFresnel = actor::fresnel(px.gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float mask = actor::emissiveSharpen(emMask);
        float emMap = sampleMap(actor::emissiveTextureMap, uv.maps.emissive).x * invertBy(emFresnel, E.inverse());

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? E.color(uv.maps.emissiveColor, px.objectPos, i) :
                         mat(EmissiveColor).xyz;
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) * mat(FresnelStrength)) *
                           roughDetail;
        float3 color = E.lay(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? L.packedMetal(dye.tex) : sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(px.objectPos);
        color = blood.albedo(color);
        // The override colour on the rim before the hit flash too, by the mapped normal's glow.
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight,
                                    E.sum(E.term(mask, emMap, uv.maps.emissive) * blood.emissionScale(), glowBefore,
                                          hit.emission())) + glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uv.maps.albedo).w, actor::boundsAngle(px.objectPos), i);
        HeroFinishIn finishIn;
        finishIn.viewVec = px.viewVec;
        finishIn.viewNormal = nvFrosted;
        finishIn.unitViewNormal = nvFrostedUnit;
        finishIn.geomNormal = px.geomNormal;
        finishIn.dyeMaskUv = uv.dyeMask;
        X.finish(s, lerp(lit, over.xyz, over.w * glow), finishIn, i);
        return s;
    }
};
