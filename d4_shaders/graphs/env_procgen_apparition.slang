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

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvProcgenApparition : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        // The twitch, as ActorTwitchUvs moves transform 2's UV.
        float time = scene::time(), twitchT = time * mat(EyeballTwitchSpeed);
        float mask = sampleMapWith(worldDyeMask, variationSampler, i.texcoord9().xy).x;
        float2 dir = sampleMap(worldDyeMask, i.texcoord12().xy).yz - 0.5;
        float2 uv = i.texcoord10().zw;
        float2 twitch = actor::eyeTwitch(mask, dir, twitchT).moved(uv);
        float twitched = float(sign(mask)), still = 1.0 - twitched;

        // The ghost noises around the bounds' axis; the seam-free gradient folds the angle.
        float3 objAxes = liquidAxes(i.texcoord7().xyz);
        objAxes = mat(InvertCylindricalUVs) > 0.5 ? -objAxes : objAxes;
        float3 boundsLo = liquidAxes(actor::boundsMin().xyz), boundsHi = liquidAxes(actor::boundsMax().xyz);
        float3 size = boundsHi - boundsLo;
        float2 cylUv = liquidCylinderUv(objAxes, boundsLo, boundsHi);
        float folded = seamlessTurns(cylUv.x);
        float2 dx = float2(ddxCoarse(folded), ddxCoarse(cylUv.y)), dy = float2(ddyCoarse(folded), ddyCoarse(cylUv.y));
        float2 warp = sampleMap(tex10, float2(cylUv.x + time * 0.100000001, cylUv.y - time * 0.0500000007)).xy * 0.800000012;
        float ghostA = tex42.SampleGrad(d4Sampler0, float2(cylUv.x - time * 0.0500000007, cylUv.y - time * 0.0500000007),
                                        dx, dy).x;
        float2 at = float2(ceil(max(size.x, size.y)) * cylUv.x - time * 0.100000001 + warp.x,
                           cylUv.y * size.z - time * 0.100000001 + warp.y);
        float ghost = powExp2(ghostA, 3.0) + tex42.SampleGrad(d4Sampler0, at, dx, dy).x;

        // The view's angle to the object's position (scaled by the bounds) steers a noise.
        float3 rawSize = actor::boundsMax().xyz - actor::boundsMin().xyz;
        float angle = acos(normalize(mul((float3x3)scene::view(), i.texcoord7().xyz / rawSize)).z) * asfloat(0x3EA2F982u);
        float2 toward = normalize(mul((float3x3)scene::view(), i.texcoord7().xyz)).xy;
        float2 noiseUv = (min(max((angle * toward) * rsqrt(dot(toward, toward)), -1.0), 1.0) + 1.0) * 2.5;
        float noise = tex159.SampleBias(d4Sampler0, float2(noiseUv.x, noiseUv.y + time * 0.0500000007), gStatic[107].w + 1.0).x;

        float3 view = normalize(normalize(-i.viewPosition()));
        float rim = pow(1.0 - abs(dot(view, normalize(i.viewNormal()))), mat(GhostEmissiveFresnelPower));
        rim = saturate((rim * 0.600000024) * (min(max(noise, 0.0), 1.0) * 0.5 + 0.5));
        float glow = saturate(mat(EmissiveMultiplier) * ghost + rim);
        float lit = (noise * noise) * ghost + rim;
        float rampAt = sampleMap(tex197, warp + noiseUv).x + lit;
        float3 ramp = sampleMapWith(tex193, rampSampler, float2(rampAt, rampAt)).rgb;

        float3 color = sampleMap(albedo, twitch).rgb * twitched + sampleMap(albedo, uv).rgb * still;
        float3 hsv = rgbToHsv(color);
        float valueSq = hsv.z * hsv.z;
        float hue = rgbToHsv(float3(valueSq * 0.0343029983 + 0.0134730004, valueSq * 0.0361739993 + 0.0220129993,
                                      valueSq * 5.70000011e-05)).x;
        float3 tinted = hsvToRgb(float3(hue, hsv.y, min(max(hsv.z, 0.0), 1.0) * 0.899999976 + 0.100000001));
        float3 glowColor = float3(glow * 0.391890019 + 0.0179360006, glow * 0.518047988 + 0.481952012,
                                  0.0986889973 - glow * 0.0986889973);

        float3 twitchN = unpackNormal(sampleMap(normal, twitch).xy),
               stillN = unpackNormal(sampleMap(normal, i.texcoord11().zw).xy);
        float emission = sampleMap(tex86, twitch).x * twitched + sampleMap(tex86, i.texcoord8().xy).x * still;

        Surface o;
        o.albedo = lerp(tinted, lerp(ramp, glowColor, noise), saturate(lit));
        o.roughness = sampleMap(roughness, twitch).x * twitched + sampleMap(roughness, i.texcoord8().xy).x * still;
        o.metal = gbuffer::encodeMetal(sampleMap(metal, i.texcoord10().xy).x);
        o.ao = sampleMap(ao, i.texcoord11().xy).x;
        o.normal = twitchN * twitched + stillN * still;
        o.emission = env::unexposed(mat(EmissiveMultiplier) * emission);
        o.coverage = 1.0;
        o.alpha = 1.0;
        return o;
    }
};
