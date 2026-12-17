// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_apparitions_monster_opaque_pbr`: an apparition of the monster. Its
// maps are read twice, the second time where the eye twitches (ActorTwitchUvs'
// jitter, taken here per pixel), and the variation mask's sign picks one. Its
// colour is the albedo's saturation on a fixed hue, brightened by its value,
// under a glow: two ghost noises scrolled around the bounds' axis and a rim
// read a colour ramp. The normal map is written as the view normal.

#include "prelude.slangh"

/// The apparition's sets: the object position, the twitch's mask and direction, and
/// the maps where nothing twitches.
struct ApparitionUvs
{
    float3 objectPos;
    float2 twitchMask, twitchDir, metal, albedo, ao, normal, still;

    __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        still = i.texcoord8().xy;
        twitchMask = i.texcoord9().xy;
        split(i.texcoord10(), metal, albedo);
        split(i.texcoord11(), ao, normal);
        twitchDir = i.texcoord12().xy;
    }
};

public struct EnvProcgenApparition : IViewGraph
{
    static const float kScrollFast = 0.1;
    static const float kScrollSlow = 0.05;
    static const float kWarpStrength = 0.8;
    static const float kGhostPower = 3.0;
    static const float kInvPi = asfloat(0x3EA2F982u);
    static const float kSteerSpread = 2.5;
    static const float kRimStrength = 0.6;
    /// The tint's hue, from the value squared.
    static const float3 kHueSlope = float3(0.034303, 0.036174, 5.70000011e-05);
    static const float3 kHueBase = float3(0.013473, 0.022013, 0.0);
    static const float kValueScale = 0.9;
    static const float kValueFloor = 0.1;
    /// The glow's colour, from its strength.
    static const float3 kGlowSlope = float3(0.39189002, 0.518048, 0.098689);
    static const float3 kGlowBase = float3(0.017936, 0.481952, 0.098689);

    public static Surface evaluate(Interpolants i)
    {
        ApparitionUvs at = ApparitionUvs(i);
        // The twitch, as ActorTwitchUvs moves transform 2's UV.
        float time = scene::time(), twitchT = time * mat(EyeballTwitchSpeed);
        float mask = sampleMapWith(worldDyeMask, variationSampler, at.twitchMask).x;
        float2 dir = sampleMap(worldDyeMask, at.twitchDir).yz - 0.5;
        float2 uv = at.albedo;
        float2 twitch = actor::eyeTwitch(mask, dir, twitchT).moved(uv);
        float twitched = float(sign(mask)), still = 1.0 - twitched;

        // The ghost noises around the bounds' axis; the seam-free gradient folds the angle.
        float3 objAxes = liquidAxes(at.objectPos);
        objAxes = matOn(InvertCylindricalUVs) ? -objAxes : objAxes;
        float3 boundsLo = liquidAxes(actor::boundsMin().xyz), boundsHi = liquidAxes(actor::boundsMax().xyz);
        float3 size = boundsHi - boundsLo;
        float2 cylUv = liquidCylinderUv(objAxes, boundsLo, boundsHi);
        float folded = seamlessTurns(cylUv.x);
        float2 dx = float2(ddxCoarse(folded), ddxCoarse(cylUv.y)), dy = float2(ddyCoarse(folded), ddyCoarse(cylUv.y));
        float2 warp = sampleMap(env::ghostWarpMap, float2(cylUv.x + time * kScrollFast, cylUv.y - time * kScrollSlow)).xy * kWarpStrength;
        float ghostA = env::ghostNoiseMap.SampleGrad(d4Sampler0, float2(cylUv.x - time * kScrollSlow, cylUv.y - time * kScrollSlow),
                                                    dx, dy).x;
        float2 ghostUv = float2(ceil(max(size.x, size.y)) * cylUv.x - time * kScrollFast + warp.x,
                                cylUv.y * size.z - time * kScrollFast + warp.y);
        float ghost = powExp2(ghostA, kGhostPower) + env::ghostNoiseMap.SampleGrad(d4Sampler0, ghostUv, dx, dy).x;

        // The view's angle to the object's position (scaled by the bounds) steers a noise.
        float3 rawSize = actor::boundsMax().xyz - actor::boundsMin().xyz;
        float angle = acos(normalize(mul((float3x3)scene::view(), at.objectPos / rawSize)).z) * kInvPi;
        float2 toward = normalize(mul((float3x3)scene::view(), at.objectPos)).xy;
        float2 noiseUv = (min(max((angle * toward) * rsqrt(dot(toward, toward)), -1.0), 1.0) + 1.0) * kSteerSpread;
        float noise = env::ghostSteerMap.SampleBias(d4Sampler0, float2(noiseUv.x, noiseUv.y + time * kScrollSlow), scene::mipBias() + 1.0).x;

        float3 view = normalize(normalize(-i.viewPosition()));
        float rim = pow(1.0 - abs(dot(view, normalize(i.viewNormal()))), mat(GhostEmissiveFresnelPower));
        rim = saturate((rim * kRimStrength) * (min(max(noise, 0.0), 1.0) * 0.5 + 0.5));
        float glow = saturate(mat(EmissiveMultiplier) * ghost + rim);
        float lit = (noise * noise) * ghost + rim;
        float rampAt = sampleMap(env::ghostRampNoiseMap, warp + noiseUv).x + lit;
        float3 ramp = sampleMapWith(env::ghostRampMap, rampSampler, float2(rampAt, rampAt)).rgb;

        float3 color = sampleMap(albedo, twitch).rgb * twitched + sampleMap(albedo, uv).rgb * still;
        float3 hsv = rgbToHsv(color);
        float valueSq = hsv.z * hsv.z;
        float hue = rgbToHsv(float3(valueSq * kHueSlope.x + kHueBase.x, valueSq * kHueSlope.y + kHueBase.y,
                                      valueSq * kHueSlope.z)).x;
        float3 tinted = hsvToRgb(float3(hue, hsv.y, min(max(hsv.z, 0.0), 1.0) * kValueScale + kValueFloor));
        float3 glowColor = float3(glow * kGlowSlope.x + kGlowBase.x, glow * kGlowSlope.y + kGlowBase.y,
                                  kGlowBase.z - glow * kGlowSlope.z);

        float3 twitchN = unpackNormal(sampleMap(normal, twitch).xy),
               stillN = unpackNormal(sampleMap(normal, at.normal).xy);
        float emission = sampleMap(emissiveMaskMap, twitch).x * twitched + sampleMap(emissiveMaskMap, at.still).x * still;

        Surface o;
        o.albedo = lerp(tinted, lerp(ramp, glowColor, noise), saturate(lit));
        o.roughness = sampleMap(roughness, twitch).x * twitched + sampleMap(roughness, at.still).x * still;
        o.metal = gbuffer::encodeMetal(sampleMap(metal, at.metal).x);
        o.ao = sampleMap(ao, at.ao).x;
        o.normal = twitchN * twitched + stillN * still;
        o.emission = unexposed(mat(EmissiveMultiplier) * emission);
        o.coverage = 1.0;
        o.alpha = 1.0;
        return o;
    }
};
