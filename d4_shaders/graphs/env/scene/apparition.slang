// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The apparition's ghost colour (EnvProcgenApparition's, over one albedo), and
// `monster_opaque_apparitions_addon`'s last pass: that colour laid over the monster's
// G-buffer, softly where the surface meets the depth behind it.

#include "prelude.slangh"

__include "graphs/env/scene/procgen_apparition";

/// The ghost at a pixel: two noises scrolled around the bounds' axis (@c noise), a rim
/// (@c rim), and what the two reads of the colour ramp take from them.
struct ApparitionGhost
{
    float2 warp, steerUv;
    /// The noise the view's angle to the object's position steers.
    float steer;
    float noise, rim, lit;

    __init(float3 objectPos, float3 viewPos, float3 viewNormal)
    {
        float time = scene::time();
        // The bounds' cylinder; the seam-free gradient folds the angle.
        float3 objAxes = liquidAxes(objectPos);
        objAxes = matOn(InvertCylindricalUVs) ? -objAxes : objAxes;
        float3 boundsLo = liquidAxes(actor::boundsMin().xyz), boundsHi = liquidAxes(actor::boundsMax().xyz);
        float3 size = boundsHi - boundsLo;
        float2 cylUv = liquidCylinderUv(objAxes, boundsLo, boundsHi);
        float folded = seamlessTurns(cylUv.x);
        float2 dx = float2(ddxCoarse(folded), ddxCoarse(cylUv.y)), dy = float2(ddyCoarse(folded), ddyCoarse(cylUv.y));

        float fast = time * EnvProcgenApparition.kScrollFast, slow = time * EnvProcgenApparition.kScrollSlow;
        warp = sampleMap(env::ghostWarpMap, float2(cylUv.x + fast, cylUv.y - slow)).xy *
               EnvProcgenApparition.kWarpStrength;
        float noiseA = env::ghostNoiseMap.SampleGrad(d4Sampler0, float2(cylUv.x - slow, cylUv.y - slow), dx, dy).x;
        float2 warpedUv = float2(ceil(max(size.x, size.y)) * cylUv.x - fast + warp.x,
                                 cylUv.y * size.z - fast + warp.y);
        noise = powExp2(noiseA, EnvProcgenApparition.kGhostPower) +
                env::ghostNoiseMap.SampleGrad(d4Sampler0, warpedUv, dx, dy).x;

        float3 rawSize = actor::boundsMax().xyz - actor::boundsMin().xyz;
        float angle = acos(normalize(mul((float3x3)scene::view(), objectPos / rawSize)).z) *
                      EnvProcgenApparition.kInvPi;
        float2 toward = normalize(mul((float3x3)scene::view(), objectPos)).xy;
        steerUv = (min(max((angle * toward) * rsqrt(dot(toward, toward)), -1.0), 1.0) + 1.0) *
                  EnvProcgenApparition.kSteerSpread;
        steer = env::ghostSteerMap.SampleBias(d4Sampler0, float2(steerUv.x, steerUv.y + slow),
                                              scene::mipBias() + 1.0).x;

        float3 view = normalize(normalize(-viewPos));
        float fresnel = pow(1.0 - abs(dot(view, normalize(viewNormal))), mat(GhostEmissiveFresnelPower));
        rim = saturate((fresnel * EnvProcgenApparition.kRimStrength) * (min(max(steer, 0.0), 1.0) * 0.5 + 0.5));
        lit = (steer * steer) * noise + rim;
    }

    /// What the ghost adds to the emission's mask.
    float glow() { return rim + noise; }

    /// @p color's saturation on the fixed hue, brightened by its value, under the ramp and
    /// the glow's colour.
    float3 over(float3 color)
    {
        float strength = saturate(mat(EmissiveMultiplier) * noise + rim);
        float rampAt = sampleMap(env::ghostRampNoiseMap, warp + steerUv).x + lit;
        float3 ramp = sampleMapWith(env::ghostRampMap, rampSampler, float2(rampAt, rampAt)).rgb;

        float3 hueSlope = EnvProcgenApparition.kHueSlope, hueBase = EnvProcgenApparition.kHueBase;
        float3 hsv = rgbToHsv(color);
        float valueSq = hsv.z * hsv.z;
        float hue = rgbToHsv(float3(valueSq * hueSlope.x + hueBase.x, valueSq * hueSlope.y + hueBase.y,
                                      valueSq * hueSlope.z)).x;
        float value = min(max(hsv.z, 0.0), 1.0) * EnvProcgenApparition.kValueScale + EnvProcgenApparition.kValueFloor;
        float3 tinted = hsvToRgb(float3(hue, hsv.y, value));
        float3 glowSlope = EnvProcgenApparition.kGlowSlope, glowBase = EnvProcgenApparition.kGlowBase;
        float3 glowColor = float3(strength * glowSlope.x + glowBase.x, strength * glowSlope.y + glowBase.y,
                                  glowBase.z - strength * glowSlope.z);
        return lerp(tinted, lerp(ramp, glowColor, steer), saturate(lit));
    }
};

/// The addon's sets: the object position, then the maps'.
struct ApparitionAddonUvs
{
    float3 objectPos;
    float2 roughness, albedo, ao, normal;

    __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        roughness = i.texcoord8().xy;
        split(i.texcoord9(), albedo, ao);
        normal = i.texcoord10().xy;
    }
};

/// The normal map is written as the view normal, as EnvProcgenApparition's is.
public struct EnvApparitionAddon : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ApparitionAddonUvs uv = ApparitionAddonUvs(i);
        ApparitionGhost ghost = ApparitionGhost(uv.objectPos, i.viewPosition(), i.viewNormal());

        Surface o;
        o.albedo = ghost.over(sampleMap(albedo, uv.albedo).rgb);
        o.roughness = sampleMap(roughness, uv.roughness).x;
        o.metal = gbuffer::encodeMetal(0.0);
        o.ao = sampleMap(ao, uv.ao).x;
        o.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
        o.emission = unexposed(ghost.glow());
        o.coverage = 1.0;
        o.alpha = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(AlphaSoftDistance));
        return o;
    }
};
