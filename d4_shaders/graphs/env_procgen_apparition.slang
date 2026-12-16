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

#define mat(name) D4_MAT_##name

public struct EnvProcgenApparition : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        // The twitch, as ActorTwitchUvs moves transform 2's UV.
        float time = d4Time(), twitchT = time * mat(EyeballTwitchSpeed);
        float mask = d4SampleWith(worldDyeMask, variationSampler, i.texcoord9().xy).x;
        float2 dir = d4Sample(worldDyeMask, i.texcoord12().xy).yz - 0.5;
        float hash = d4Hash(mask);
        float phase = mask + twitchT * 2.0;
        float hi = (min(max(sin(phase), -1.0), 1.0) + 1.0) * 0.075000003 + 0.150000006;
        float lo = (min(max(cos(phase), -1.0), 1.0) + 1.0) * 0.075000003 + -0.300000012;
        float jitterX = min(max(sin((min(max(mask * 2.0, 0.0), 1.0) + 2.0) * twitchT), lo), hi);
        float jitterY = min(max(cos((twitchT * 4.0) * hash), lo), hi);
        float shakeCos = cos(twitchT * 150.0), shakeSin = sin(twitchT * 150.0);
        float pull = (min(max(cos(mask * twitchT), -1.0), 1.0) + 1.0) * 0.0599999987 + -0.0599999987;
        float jitterGain = 0.0399999991 - min(max(phase, 0.0), 2.0) * asfloat(0x3BF5C28Eu);
        float pullWeight = abs(jitterX) / hi;
        float2 uv = i.texcoord10().zw;
        float2 twitch = float2((uv.x - ((dir.x * 0.0799999982) * pull) * pullWeight) +
                                   (jitterGain * jitterX + shakeCos * 0.000150000007) * mat(EyeballTwitchScale),
                               (uv.y - ((dir.y * -0.0799999982) * pull) * pullWeight) +
                                   (jitterGain * jitterY + (shakeCos + shakeSin) * 0.000150000007) * mat(EyeballTwitchScale));
        float twitched = float(sign(mask)), still = 1.0 - twitched;

        // The ghost noises around the bounds' axis; the seam-free gradient folds the angle.
        float3 objAxes = liquidAxes(i.texcoord7().xyz);
        objAxes = mat(InvertCylindricalUVs) > 0.5 ? -objAxes : objAxes;
        float3 boundsLo = liquidAxes(d4BoundsMin().xyz), boundsHi = liquidAxes(d4BoundsMax().xyz);
        float3 size = boundsHi - boundsLo;
        float2 cylUv = liquidCylinderUv(objAxes, boundsLo, boundsHi);
        float folded = d4SeamlessTurns(cylUv.x);
        float2 dx = float2(d4DdxCoarse(folded), d4DdxCoarse(cylUv.y)), dy = float2(d4DdyCoarse(folded), d4DdyCoarse(cylUv.y));
        float2 warp = d4Sample(tex10, float2(cylUv.x + time * 0.100000001, cylUv.y - time * 0.0500000007)).xy * 0.800000012;
        float ghostA = tex42.SampleGrad(d4Sampler0, float2(cylUv.x - time * 0.0500000007, cylUv.y - time * 0.0500000007),
                                        dx, dy).x;
        float2 at = float2(ceil(max(size.x, size.y)) * cylUv.x - time * 0.100000001 + warp.x,
                           cylUv.y * size.z - time * 0.100000001 + warp.y);
        float ghost = d4Pow(ghostA, 3.0) + tex42.SampleGrad(d4Sampler0, at, dx, dy).x;

        // The view's angle to the object's position (scaled by the bounds) steers a noise.
        float3 rawSize = d4BoundsMax().xyz - d4BoundsMin().xyz;
        float angle = acos(normalize(mul((float3x3)d4View(), i.texcoord7().xyz / rawSize)).z) * asfloat(0x3EA2F982u);
        float2 toward = normalize(mul((float3x3)d4View(), i.texcoord7().xyz)).xy;
        float2 noiseUv = (min(max((angle * toward) * rsqrt(dot(toward, toward)), -1.0), 1.0) + 1.0) * 2.5;
        float noise = tex159.SampleBias(d4Sampler0, float2(noiseUv.x, noiseUv.y + time * 0.0500000007), gStatic[107].w + 1.0).x;

        float3 view = normalize(normalize(-i.viewPosition()));
        float rim = pow(1.0 - abs(dot(view, normalize(i.viewNormal()))), mat(GhostEmissiveFresnelPower));
        rim = saturate((rim * 0.600000024) * (min(max(noise, 0.0), 1.0) * 0.5 + 0.5));
        float glow = saturate(mat(EmissiveMultiplier) * ghost + rim);
        float lit = (noise * noise) * ghost + rim;
        float rampAt = d4Sample(tex197, warp + noiseUv).x + lit;
        float3 ramp = d4SampleWith(tex193, rampSampler, float2(rampAt, rampAt)).rgb;

        float3 color = d4Sample(albedo, twitch).rgb * twitched + d4Sample(albedo, uv).rgb * still;
        float3 hsv = d4RgbToHsv(color);
        float valueSq = hsv.z * hsv.z;
        float hue = d4RgbToHsv(float3(valueSq * 0.0343029983 + 0.0134730004, valueSq * 0.0361739993 + 0.0220129993,
                                      valueSq * 5.70000011e-05)).x;
        float3 tinted = d4HsvToRgb(float3(hue, hsv.y, min(max(hsv.z, 0.0), 1.0) * 0.899999976 + 0.100000001));
        float3 glowColor = float3(glow * 0.391890019 + 0.0179360006, glow * 0.518047988 + 0.481952012,
                                  0.0986889973 - glow * 0.0986889973);

        float3 twitchN = d4UnpackNormal(d4Sample(normal, twitch).xy),
               stillN = d4UnpackNormal(d4Sample(normal, i.texcoord11().zw).xy);
        float emission = d4Sample(tex86, twitch).x * twitched + d4Sample(tex86, i.texcoord8().xy).x * still;

        D4Surface o;
        o.albedo = lerp(tinted, lerp(ramp, glowColor, noise), saturate(lit));
        o.roughness = d4Sample(roughness, twitch).x * twitched + d4Sample(roughness, i.texcoord8().xy).x * still;
        o.metal = d4EncodeMetal(d4Sample(metal, i.texcoord10().xy).x);
        o.ao = d4Sample(ao, i.texcoord11().xy).x;
        o.normal = twitchN * twitched + stillN * still;
        o.emission = d4Unexposed(mat(EmissiveMultiplier) * emission);
        o.coverage = 1.0;
        o.alpha = 1.0;
        return o;
    }
};
