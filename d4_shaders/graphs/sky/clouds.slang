// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sky's cloud cards (V5 round 4, fork K) under roots/sky/sky_ps.slang.

#include "prelude.slangh"

/// `cloud_2d_dynamic_horizon`: the albedo through the effects' fog as far off as the card's
/// fog depth, tinted; its alpha the band between the start and end height ramps.
public struct SkyCloudHorizon : ISkyGraph
{
    /// The view depth the card's fog is measured at [inferred: the clouds' far distance].
    static const float kFogDepth = -1000.0;

    public static float4 evaluate(Interpolants i)
    {
        float3 v = i.viewPosition();
        float z = sky::worldHeight(v);
        float fadeOut = smoothCurve(sky::heightRamp(z, mat(EnvAlphaEndMin), mat(EnvAlphaEndMax)));
        float fadeIn = smoothCurve(sky::heightRamp(z, mat(EnvAlphaStartMin), mat(EnvAlphaStartMax)));
        float alpha = saturate(powExp2(fadeIn - fadeOut, mat(AlphaPower)) * mat(AlphaBrightness));
        float3 card = float3(v.xy, kFogDepth);
        float3 world = mul(scene::inverseView(), float4(card, 1.0)).xyz;
        float3 seen = forward::fogged(sampleMap(albedo, SkyLayout.uv(i)).xyz, vfx::blendFogDistance(world), 1.0, card);
        return float4(seen * mat(ColorTint).xyz, alpha);
    }
};

/// `cloud_2d_dynamic_nofade`: the flowing albedo, toward Env Sky Pole Color at the horizon, lit
/// by the sky's ambient and by the lights through the cloud (its translucent colour, absorbed
/// and powdered over its depth, brighter toward the sun); its cover from the density between
/// the clear and cloudy ranges, which the weather's overcast blends between.
public struct SkyCloudsOvercast : ISkyGraph
{
    /// The tilt (radians) of the normal the sun's rim is taken on, less a step as it clouds over.
    static const float kTiltBase = -1.35;
    static const float kTiltStep = 0.049999952;
    /// The density's power for the cover, and its scale for the depth.
    static const float kDensityPower = 3.0;
    static const float kDepthScale = 10.0;
    /// How sharply the pole (straight down the world) and the horizon take over.
    static const float kPolePower = 6.0;
    static const float kHorizonPower = 10.0;
    /// How much of the depth the pole takes away.
    static const float kPoleShade = 0.95;
    /// The normal's tilt for the sun's light through the cloud.
    static const float kTranslucencyNormalScale = 3.0;
    /// The sun behind the cloud: the power of its glow, the scale of its rim, and how much more
    /// a face toward it lets through.
    static const float kBackGlowPower = 50.0;
    static const float kRimScale = 50.0;
    static const float kFacingScale = 3.6666665;
    /// exp2 of the depth by these: what the cloud absorbs (exp(-0.2 d)) and its powder.
    static const float kAbsorbRate = -0.28853902;
    static const float kPowderRate = -1.4426954;
    /// The overcast's power toward the light without the sun's glow.
    static const float kOvercastPower = 0.25;
    /// The alpha's scale over the cover.
    static const float kAlphaScale = 1.5;

    public static float4 evaluate(Interpolants i)
    {
        float2 uv = sky::cloudUv(i);
        sky::CloudFlow f = sky::cloudFlow(i, uv, mat(FlowPower), mat(FlowSpeed));
        float3 n = sky::flowNormal(f);
        n.xy = n.xy * mat(EnvNormalIntensity);
        float density = sampleMap(sky::cloudDensityMap, uv).x;
        float3 viewN = tangentToView(n, i);
        float overcast = smoothCurve(
            sky::heightRamp(scene::overcast(), mat(EnvSkyWeatherOvercastStart), mat(EnvSkyWeatherOvercastEnd)));
        float3 worldN = normalize(viewToWorld(viewN));
        float tilt = kTiltBase - overcast * kTiltStep;
        float s = sin(tilt), c = cos(tilt);
        float most = (mat(SkyCloudyMax) - mat(SkyClearMax)) * overcast + mat(SkyClearMax);
        float gamma = (mat(SkyCloudyGamma) - mat(SkyClearGamma)) * overcast + mat(SkyClearGamma);
        float least = (mat(SkyCloudyMin) - mat(SkyClearMin)) * overcast + mat(SkyClearMin);
        float pole = powExp2(dot(float3(0.0, 0.0, -1.0), worldN), kPolePower);
        float shaped = powExp2(min(max(saturate(powExp2(density, kDensityPower)), 0.0) / most, 1.0), 1.0 / gamma);
        float coverage = saturate(max(least, shaped));
        float3 turned = float3(viewN.x, dot(viewN.yz, float2(c, -s)), dot(viewN.yz, float2(s, c)));
        float horizon = saturate(powExp2(abs(viewToWorld(i.viewNormal()).z), kHorizonPower));
        float poleShade = (saturate(1.0 - pole) - 1.0) * kPoleShade + 1.0;
        float depth = (density * kDepthScale) * poleShade;

        float3 sunDir = scene::sunDirection();
        float3 translucent = sky::flowSample(sky::cloudTranslucencyMap, f).xyz;
        float3 tilted = normalize(float3(n.xy * kTranslucencyNormalScale, n.z));
        float backLit = saturate(dot(-sunDir, i.viewNormal()));
        float rim = saturate(dot(turned, sunDir));
        float cover = (scene::overcast() - coverage) * horizon + coverage;
        float3 absorbed = exp2(depth * kAbsorbRate) * translucent;
        float powder = 1.0 - exp2(depth * kPowderRate);
        float facing = saturate(dot(tilted, viewToTangent(sunDir, i)));
        float glow = powExp2(backLit, kBackGlowPower) * (rim * kRimScale - 1.0) + 1.0;
        float3 through = ((absorbed * mat(EnvTranslucencyScale)) * (mat(EnvTranslucencyAlphaInfluence) * cover)) * powder;
        float3 lit = glow * through * (facing * kFacingScale + 1.0);
        float3 translucency = powExp2(overcast, kOvercastPower) * (through - lit) + lit;

        float3 surface = sky::flowSample(albedo, f).xyz;
        surface = saturate((mat(EnvSkyPoleColor).xyz - surface) * horizon + surface);
        float3 ambient = sky::cloudAmbient(viewToWorld(normalize(tangentToView(normalize(n), i))));
        float3 light = sky::cloudLight(i.viewPosition());
        float3 rgb = (mat(EnvSkyTranslucencyTint).xyz * translucency * light * scene::transmissionScale() + ambient) * surface;
        return float4(rgb, saturate(cover * kAlphaScale));
    }
};

/// `cloud_2d_blizzcon2019`: the flowing albedo pulled toward the atmosphere behind it (graded in
/// HSV) by Env Sky Color Influence, less where the sun's side shows, brighter by day; lit by
/// the sky's ambient and the lights through the cloud (absorbed and powdered over its depth);
/// its alpha up the start ramp.
public struct SkyCloudsGraded : ISkyGraph
{
    /// How sharply the pole (straight down the world) takes over, and how much of the depth it
    /// takes away.
    static const float kPolePower = 6.0;
    static const float kPoleShade = 0.95;
    /// exp2 of the depth by this, less Env Cloud Powder Scale: the powder (exp(-10 d)).
    static const float kPowderRate = -14.42695;

    public static float4 evaluate(Interpolants i)
    {
        float3 v = i.viewPosition();
        float2 uv = sky::cloudUv(i);
        sky::CloudFlow f = sky::cloudFlow(i, uv, mat(FlowPower), mat(FlowSpeed));
        float z = sky::worldHeight(v);
        float3 n = sky::flowNormal(f);
        float tilt = mat(RotationX) * kDegreesToRadians;
        float3 sunT = viewToTangent(scene::sunDirection(), i);
        float s = sin(tilt), c = cos(tilt);
        float boost = smoothScaled(sky::heightRamp(z, mat(EnvNormalMultiplierMaskStart), mat(EnvNormalMultiplierMaskEnd)),
                                   mat(EnvCloudNormalBoostForTranslucency));
        float3 unit = normalize(float3(n.xy * mat(EnvNormalIntensity), n.z));
        float3 viewN = tangentToView(unit, i);
        float3 turned = float3(sunT.x, dot(sunT.yz, float2(c, -s)), dot(sunT.yz, float2(s, c)));
        float3 boosted = normalize(float3(unit.xy * boost, unit.z));
        float3 worldN = normalize(viewToWorld(viewN));
        float pole = powExp2(dot(float3(0.0, 0.0, -1.0), worldN), kPolePower);
        float sunSide = saturate(saturate(dot(boosted, turned)) * mat(EnvCloudSunBoost));

        float3 albedoColor = sky::flowSample(albedo, f).xyz;
        float3 graded = hsvToRgb(hsvShift(rgbToHsv(sky::scatter(normalize(v))), mat(HSVHueShift), mat(HSVSaturation),
                                          mat(HSVValue)));
        float poleShade = (saturate(1.0 - pole) - 1.0) * kPoleShade + 1.0;
        float thickness = (sampleMap(sky::cloudDensityMap, uv).x - 1.0) * mat(EnvTranslucencyAlphaInfluence) + 1.0;
        float mask = powExp2(sunSide, mat(EnvAlbedoMaskPower));
        float depth = (mat(EnvCloudDepthScale) * thickness) * poleShade;
        float3 translucent = sky::flowSample(sky::cloudTranslucencyMap, f).xyz;
        float3 tinted = mat(EnvSkyColorInfluence) * ((graded - albedoColor) + (albedoColor - graded) * mask) + albedoColor;
        float absorb = exp2((depth * kNegLog2E) * mat(EnvCloudAbsorption));
        float powder = 1.0 - exp2((depth * kPowderRate) * (1.0 - saturate(mat(EnvCloudPowderScale))));
        float add = mat(EnvAlbedoAdd) * (scene::daylight() * 0.5 + 0.5);
        float dayScale = (1.0 - mat(EnvTranslucencyScaleNight)) * scene::daylight() + mat(EnvTranslucencyScaleNight);
        float fade = saturate(powExp2(mat(AlphaScalar) * thickness, mat(AlphaPower)));
        float alpha = smoothScaled(sky::heightRamp(z, mat(EnvAlphaStartMin), mat(EnvAlphaStartMax)), fade);
        float3 surface = saturate(((add - add * mask) + tinted) + (mat(EnvSkyAlbedoColorBoost) * tinted - tinted) * sunSide);

        float3 ambient = sky::cloudAmbient(viewToWorld(normalize(viewN)));
        float3 light = sky::cloudLight(v);
        float3 through = ((((absorb * translucent) * mat(EnvTranslucencyScale)) * powder) * mat(EnvSkyTranslucencyTint).xyz) *
                         dayScale;
        return float4((through * light * scene::transmissionScale() + ambient) * surface, alpha);
    }
};
