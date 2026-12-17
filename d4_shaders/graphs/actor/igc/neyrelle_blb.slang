// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Neyrelle's BLB cinematic programs (`IGC_BLB_1180_FX_..._neyrelle_arm_closeup`,
// `IGC_BLB_1230_FX_opaque_subsurface_pbr_neyrelle`): the IGC effect-R&D maps (flowing,
// swapped for a second set past the scalar frame, detail normals over both sets), with a
// vein-faded noise glow along the frame's band that burns the albedo towards a blue.

#include "prelude.slangh"
__include "graphs/actor/igc/fx_rnd";
__include "graphs/actor/igc/fx_rnd_detail";

/// The scalar frame's early and late offsets, the edges' power, the nearness's gain, the
/// fade's power, the noise's exponent, the darkening's gain and the fade's weight in it, the
/// blue's gain and colour, the normal's band scale, the burn's gain, the overdrive's lift
/// and power, the animated emission's gain, and the wet's darkening and smoothing.
static const float kNeyrelleEarly = 0.1;
static const float kNeyrelleLate = 0.12;
static const float kNeyrelleEdgePower = 0.8;
static const float kNeyrelleNearGain = 3.3333333;
static const float kNeyrelleFadePower = 4.0;
static const float kNeyrelleNoiseExponent = 6.0;
static const float kNeyrelleDarkGain = 3.0;
static const float kNeyrelleFadeWeight = 22.0;
static const float3 kNeyrelleBlue = float3(0.054592, 0.284452, 1.0);
static const float kNeyrelleBandScale = 555.0;
static const float kNeyrelleBurn = 49.0;
static const float kNeyrelleOverdriveLift = 0.15;
static const float kNeyrelleOverdrivePower = 5.0;
static const float kNeyrelleEmissiveGain = 200.0;
static const float kNeyrelleWetDarkening = 0.39;
static const float kNeyrelleWetSmoothing = 0.36;

/// The BLB scalar frame: the scalar map (16) against IGC_ScalarFrame_Neyrelle plus its
/// offset, and against that less a tenth and less 0.12. Two mixes (the edge squared and
/// crossed with the earlier one, the overdrive added when toggled) and two bands.
struct IgcNeyrelleScalar
{
    float mix, mix2, band, bandLate, y;

    static IgcNeyrelleScalar make(IgcFxUvs uv)
    {
        float2 scalarMap = sampleMap(actor::scalarMap, uv.scalar).xy;
        float frame = mat(IGCScalarFrameNeyrelle), offset = mat(IGCScalarFrameOffsetNeyrelle);
        float past = 1.0 - saturate(scalarMap.x / (frame + offset));
        float pastEarly = 1.0 - saturate(scalarMap.x / saturate((offset - kNeyrelleEarly) + frame));
        float pastLate = 1.0 - saturate(scalarMap.x / ((offset - kNeyrelleLate) + frame));
        float edge = saturate(powExp2(past, kNeyrelleEdgePower) * 2.0);
        float edgeEarly = saturate(powExp2(pastEarly, kNeyrelleEdgePower) * 2.0);
        float near = saturate(saturate(past) * kNeyrelleNearGain);
        float nearLate = saturate(saturate(pastLate) * 2.0);
        float overAmount = saturate(toSigned(mat(IGCScalarFrameOverDriveNeyrelle)) +
                                    sampleMap(actor::overdriveMap, uv.overdrive).x);
        bool overdrive = matOn(IGCScalarFrameOverDriveToggle);
        IgcNeyrelleScalar o;
        o.mix = saturate(overdrive ? overAmount + edge * edge : edge * edge);
        o.mix2 = saturate(overdrive ? overAmount + edge * edgeEarly : edge * edgeEarly);
        o.band = saturate((1.0 - near) * near);
        o.bandLate = saturate((1.0 - nearLate) * nearLate);
        o.y = scalarMap.y;
        return o;
    }
};

/// The glow: a noise (98) and its sixth power under the vein map (122) faded to the
/// fourth, along the band; the passive glow is the vein at a power of its own.
struct IgcNeyrelleVeinGlow
{
    float noise6, fade, edge, banded, burn, darken, passive, blue;

    static IgcNeyrelleVeinGlow make(IgcFxUvs uv, float2 uvNoise, IgcNeyrelleScalar scalar)
    {
        float vein = sampleMap(actor::veinMap, uv.vein).x;
        float noise = log2(sampleMap(actor::noise2Map, uvNoise).x);
        IgcNeyrelleVeinGlow o;
        o.fade = saturate(powExp2(1.0 - vein, kNeyrelleFadePower));
        o.noise6 = exp2(noise * kNeyrelleNoiseExponent);
        o.edge = saturate(o.fade * exp2(noise));
        o.banded = scalar.band * scalar.y;
        o.burn = saturate(o.edge * 2.0) * o.banded;
        o.darken = saturate((scalar.y * kNeyrelleDarkGain) * scalar.bandLate) *
                   saturate(saturate(o.noise6 - o.fade * kNeyrelleFadeWeight) * kNeyrelleDarkGain);
        o.passive = saturate(powExp2(1.0 - vein, mat(IGCNeyrelleEmissivePassivePower)));
        o.blue = saturate(scalar.mix2 * kNeyrelleDarkGain) * o.passive;
        return o;
    }

    /// The albedo burnt (its z lifted by @p liftZ), darkened, then lerped to the blue.
    float3 tint(float3 color, float liftZ)
    {
        float3 burnt = float3(color.x - burn * color.x, color.y - burn * color.y, liftZ + color.z);
        float3 darkened = burnt - darken * burnt;
        return lerp(darkened, kNeyrelleBlue, blue);
    }

    /// What the tangent normal's tilt is scaled by.
    float normalScale(float mix) { return (((edge * (banded * kNeyrelleBandScale - 1.0) + 1.0) * mix) - 1.0) * edge +
        1.0; }
};

/// The two detailed normals lerped (@p firstN over @p secondN), z less one.
float3 igcNeyrelleNormalTilt(float3 secondN, float3 firstN, float weight)
{
    return float3((firstN.x - secondN.x) * weight + secondN.x, (firstN.y - secondN.y) * weight + secondN.y,
                  (secondN.z - 1.0) + (firstN.z - secondN.z) * weight);
}

/// The detail roughness by the mask's channels, each map offset.
float igcNeyrelleMaskRoughness(IgcFxDetailUvs detailUv, float3 mask)
{
    float rough1 = toSigned(sampleMap(detailRoughnessMap1, detailUv.set1).x) * mat(RoughnessIntensityDetailMap1) +
                   mat(RoughnessOffsetDetailMap1);
    float rough2 = toSigned(sampleMap(detailRoughnessMap2, detailUv.set2).x) * mat(RoughnessIntensityDetailMap2) +
                   mat(RoughnessOffsetDetailMap2);
    float rough3 = toSigned(sampleMap(detailRoughnessMap3, detailUv.set3).x) * mat(RoughnessIntensityDetailMap3) +
                   mat(RoughnessOffsetDetailMap3);
    return (mask.x * rough1 + mask.y * rough2) + mask.z * rough3;
}

/// The detail roughness by the dye mask's sets.
float igcNeyrelleSetRoughness(IgcFxDetailUvs detailUv, float3 inSet)
{
    return (toSigned(sampleMap(detailRoughnessMap1, detailUv.set1).x) * inSet.x * mat(RoughnessIntensityDetailMap1) +
            toSigned(sampleMap(detailRoughnessMap2, detailUv.set2).x) * inSet.y * mat(RoughnessIntensityDetailMap2)) +
           toSigned(sampleMap(detailRoughnessMap3, detailUv.set3).x) * inSet.z * mat(RoughnessIntensityDetailMap3);
}

/// The first set's normal, flowing when toggled.
float3 igcNeyrelleBaseNormal(IgcFxFlow flow, float2 uv)
{
    float3 nFlow = lerp(igcFxUnpack(sampleMap(normal, flow.offA + uv)), igcFxUnpack(sampleMap(normal, flow.offB + uv)),
                        flow.w);
    return matOn(FunctionIGCToggleFlowNormal) ? nFlow : igcFxUnpack(sampleMap(normal, uv));
}

/// The albedo of both sets, the first flowing when toggled.
float3 igcNeyrelleColor(IgcFxFlow flow, IgcFxUvs uv, float mix)
{
    float3 albedoA = sampleMap(albedo, flow.offA + uv.albedo).xyz,
                     albedoB = sampleMap(albedo, flow.offB + uv.albedo).xyz;
    float3 base = matOn(FunctionIGCToggleFlowColor) ? lerp(albedoA, albedoB, flow.w) : sampleMap(albedo, uv.albedo).xyz;
    return lerp(sampleMap(actor::albedo2Map, uv.albedo2).xyz, base, mix);
}

/// `..._neyrelle_arm_closeup`: no metal, dither or alpha; the detail sets weighted by the
/// mask's channels; a rim light coloured over the albedo; the IGC tint and contrast.
public struct IgcNeyrelleArm : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcFxUvs uv = IgcNeyrelleArmLayout.uvs(i);
        IgcFxDetailUvs detailUv = IgcNeyrelleArmLayout.details(i);
        actor::Pixel px = actor::Pixel(i);
        IgcNeyrelleScalar scalar = IgcNeyrelleScalar.make(uv);
        IgcNeyrelleVeinGlow vein = IgcNeyrelleVeinGlow.make(uv, IgcNeyrelleArmLayout.noise(i), scalar);
        IgcFxFlow flow = IgcFxFlow.make(uv.flow, uv.strength);
        float3 mask = sampleMap(dyeMaskMap, detailUv.dyeMask).xyz;

        float3 color = igcNeyrelleColor(flow, uv, scalar.mix);
        color = vein.tint(color, (color.z * kNeyrelleBurn) * vein.burn);
        float rim = powExp2(saturate(exp2(log2(1.0 - dot(normalize(px.viewDir), normalize(px.geomNormal))))),
                            mat(RimlightPower));
        float rimBand = rim * vein.banded;
        float3 lit = (mat(RimlightColorAdd).xyz * rimBand + color) +
                     (mat(RimlightColorReplace).xyz - color) * (mat(RimlightColorLerp) * rimBand);

        float rough = matOn(FunctionIGCToggleFlowRoughness) ? flow.sample(roughness, uv.roughness).x
                                                                : sampleMap(roughness, uv.roughness).x;
        float rough1 = saturate(igcNeyrelleMaskRoughness(detailUv, mask) + rough);
        float rough2 = saturate(igcNeyrelleMaskRoughness(detailUv, mask) +
                                sampleMap(actor::roughness2Map, uv.roughness2).x);
        float3 firstN = igcFxDetailNormal(igcNeyrelleBaseNormal(flow, uv.normal), detailUv, mask);
        float3 secondN = igcFxDetailNormal(igcFxUnpack(sampleMap(actor::normal2Map, uv.normal2)), detailUv, mask);
        float3 tilt = igcNeyrelleNormalTilt(secondN, firstN, scalar.mix + kFxFirstLead);
        float tiltScale = vein.normalScale(scalar.mix);
        float occlusion = matOn(FunctionIGCToggleFlowAO) ? flow.sample(ao, uv.ao).x : sampleMap(ao, uv.ao).x;
        float lift =
            saturate(powExp2(saturate(sampleMap(actor::overdriveMap, uv.overdrive).x + kNeyrelleOverdriveLift),
                             kNeyrelleOverdrivePower) * 2.0);
        float glow = (mat(RimlightIntensity) * rim +
                      ((mat(IGCEmissiveAnimMult) * kNeyrelleEmissiveGain) * saturate(vein.noise6 * vein.fade)) * lift) *
                         vein.banded +
                     (mat(IGCNeyrelleEmissivePassiveMult) * vein.passive) * saturate(scalar.mix2);

        actor::Surface s;
        s.albedo = mat(IGCColorTint).xyz * saturate(lit);
        s.roughness = mat(IGCRoughnessIntensity) *
                      saturate(mat(IGCRoughnessContrast) * ((rough2 - 0.5) + (rough1 - rough2) * scalar.mix) + 0.5);
        s.metal = 0.0;
        s.ao = saturate(lerp(sampleMap(actor::ao2Map, uv.ao2).x, occlusion, scalar.mix) * mat(AOMultiplier));
        s.viewNormal = mul(float3((tilt.x * tiltScale) * mat(IGCOverallNormalIntensity),
                                  (tilt.y * tiltScale) * mat(IGCOverallNormalIntensity),
                                  (tilt.z * tiltScale) * mat(IGCOverallNormalIntensity) + 1.0),
                           i.tangentFrame());
        s.emission = glow / viewExposure();
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// `IGC_BLB_1230_FX_opaque_subsurface_pbr_neyrelle`: no metal; the dye mask's detail sets;
/// vertex colour, wetness, the death darkening and the highlight; an opacity map.
public struct IgcNeyrelleBlbSubsurface : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcFxUvs uv = IgcNeyrelleBlbSubsurfaceLayout.uvs(i);
        IgcFxDetailUvs detailUv = IgcNeyrelleBlbSubsurfaceLayout.details(i);
        actor::Pixel px = actor::Pixel(i);
        IgcNeyrelleScalar scalar = IgcNeyrelleScalar.make(uv);
        IgcNeyrelleVeinGlow vein = IgcNeyrelleVeinGlow.make(uv, IgcNeyrelleBlbSubsurfaceLayout.noise(i), scalar);
        IgcFxFlow flow = IgcFxFlow.make(uv.flow, uv.strength);
        float3 inSet = actor::detailSetWeights(sampleMap(dyeMaskMap, detailUv.dyeMask).x);

        float occlusion = matOn(FunctionIGCToggleFlowAO) ? flow.sample(ao, uv.ao).x : sampleMap(ao, uv.ao).x;
        occlusion = lerp(sampleMap(actor::ao2Map, uv.ao2).x, occlusion, scalar.mix);
        float3 color = igcNeyrelleColor(flow, uv, scalar.mix);
        color = vein.tint(color, (vein.burn * kNeyrelleBurn) * color.z);
        float wet = actor::wetness();
        color = actor::vertexColorTinted(color, i);
        color = color * (1.0 - wet * kNeyrelleWetDarkening);

        float rough = matOn(FunctionIGCToggleFlowRoughness) ? flow.sample(roughness, uv.roughness).x
                                                                : sampleMap(roughness, uv.roughness).x;
        float rough1 = saturate(igcNeyrelleSetRoughness(detailUv, inSet) + rough);
        float rough2 = saturate(igcNeyrelleSetRoughness(detailUv, inSet) +
                                sampleMap(actor::roughness2Map, uv.roughness2).x);
        float3 firstN = igcFxDetailNormal(igcNeyrelleBaseNormal(flow, uv.normal), detailUv, inSet);
        float3 secondN = igcFxDetailNormal(igcFxUnpack(sampleMap(actor::normal2Map, uv.normal2)), detailUv, inSet);
        float3 tilt = igcNeyrelleNormalTilt(secondN, firstN, scalar.mix + kFxFirstLead);
        float tiltScale = vein.normalScale(scalar.mix);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(normalize(px.viewDir), normalize(px.geomNormal)));
        float lift =
            saturate(powExp2(saturate(sampleMap(actor::overdriveMap, uv.overdrive).x + kNeyrelleOverdriveLift),
                             kNeyrelleOverdrivePower) * 2.0);
        float glow = (((vein.banded * kNeyrelleEmissiveGain) * mat(IGCEmissiveAnimMult)) *
                      saturate(vein.noise6 * vein.fade)) * lift +
                     (mat(IGCNeyrelleEmissivePassiveMult) * vein.passive) * saturate(scalar.mix2);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(rough2, rough1, scalar.mix) * (1.0 - wet * kNeyrelleWetSmoothing);
        s.metal = 0.0;
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(float3(tilt.x * tiltScale, tilt.y * tiltScale, tilt.z * tiltScale + 1.0), i.tangentFrame());
        s.emission = actor::emitted(highlight, glow);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(actor::igcOpacityMap, IgcNeyrelleBlbSubsurfaceLayout.opacity(i)).x;
        return s;
    }
};

/// Their translucency: the colour map (11) at a strength from the thickness maps of the
/// two sets, mixed by the scalar frame.
public struct IgcNeyrelleBlbTranslucency<L : IIgcFxLayout> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        float thickness = lerp(sampleMap(actor::translucencyMap, uv.translucency2).x,
                               sampleMap(actor::igcTranslucencyMap, uv.translucency).x,
                               IgcNeyrelleScalar.make(uv).mix);
        float strength = saturate(max(mat(TranslucencyIntensity) * thickness, mat(TranslucencyMinimumBrightness)));
        return sampleMap(actor::translucencyColorMap, uv.translucencyColor).xyz * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, L.uvs(i).subsurface).x > 0.5; }
};

/// `..._neyrelle_arm_closeup`'s TEXCOORDs.
public struct IgcNeyrelleArmLayout : IIgcFxDetailLayout
{
    public static IgcFxUvs uvs(Interpolants i)
    {
        float4 tc8 = i.texcoord8(), tc9 = i.texcoord9(), tc10 = i.texcoord10(), tc11 = i.texcoord11(),
               tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc15 = i.texcoord15(), tc16 = i.texcoord16(),
               tc17 = i.texcoord17(), tc18 = i.texcoord18();
        IgcFxUvs uv;
        uv.scalar = tc8.xy;
        uv.overdrive = tc9.zw;
        uv.flow = tc16.zw;
        uv.strength = tc10.zw;
        uv.ao = tc12.zw;
        uv.ao2 = tc17.xy;
        uv.albedo = tc8.xy;
        uv.albedo2 = tc11.zw;
        uv.vein = tc17.zw;
        uv.normal = tc9.xy;
        uv.normal2 = tc12.xy;
        uv.roughness = tc18.xy;
        uv.roughness2 = tc13.xy;
        uv.translucency = tc15.xy;
        uv.translucency2 = tc10.xy;
        uv.translucencyColor = tc11.xy;
        uv.subsurface = tc13.zw;
        uv.metal = uv.emissive = uv.emissive2 = float2(0.0, 0.0);
        return uv;
    }
    public static IgcFxDetailUvs details(Interpolants i)
    {
        float4 tc14 = i.texcoord14();
        IgcFxDetailUvs detailUv;
        detailUv.set1 = tc14.xy;
        detailUv.set2 = tc14.zw;
        detailUv.set3 = i.texcoord16().xy;
        detailUv.dyeMask = i.texcoord15().zw;
        return detailUv;
    }
    public static float2 noise(Interpolants i) { return i.texcoord8().zw; }
    public static float alpha(float4 phaseA, float4 phaseB, float4 unmoved, float phaseWeight) { return 1.0; }
};

/// `IGC_BLB_1230_FX_opaque_subsurface_pbr_neyrelle`'s TEXCOORDs.
public struct IgcNeyrelleBlbSubsurfaceLayout : IIgcFxDetailLayout
{
    public static IgcFxUvs uvs(Interpolants i)
    {
        float4 tc11 = i.texcoord11(), tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(),
               tc15 = i.texcoord15(), tc16 = i.texcoord16(), tc17 = i.texcoord17(), tc19 = i.texcoord19(),
               tc20 = i.texcoord20(), tc21 = i.texcoord21();
        IgcFxUvs uv;
        uv.scalar = tc11.xy;
        uv.overdrive = tc12.zw;
        uv.flow = tc20.xy;
        uv.strength = tc13.zw;
        uv.ao = tc16.xy;
        uv.ao2 = tc20.zw;
        uv.albedo = tc11.xy;
        uv.albedo2 = tc15.xy;
        uv.vein = tc21.xy;
        uv.normal = tc12.xy;
        uv.normal2 = tc15.zw;
        uv.roughness = tc21.zw;
        uv.roughness2 = tc16.zw;
        uv.translucency = tc19.zw;
        uv.translucency2 = tc13.xy;
        uv.translucencyColor = tc14.xy;
        uv.subsurface = tc17.xy;
        uv.metal = uv.emissive = uv.emissive2 = float2(0.0, 0.0);
        return uv;
    }
    public static IgcFxDetailUvs details(Interpolants i)
    {
        float4 tc17 = i.texcoord17(), tc18 = i.texcoord18();
        IgcFxDetailUvs detailUv;
        detailUv.set1 = tc17.zw;
        detailUv.set2 = tc18.xy;
        detailUv.set3 = tc18.zw;
        detailUv.dyeMask = i.texcoord19().xy;
        return detailUv;
    }
    public static float2 noise(Interpolants i) { return i.texcoord11().zw; }
    public static float2 opacity(Interpolants i) { return i.texcoord14().zw; }
    public static float alpha(float4 phaseA, float4 phaseB, float4 unmoved, float phaseWeight) { return 1.0; }
};
