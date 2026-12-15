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
        float time = d4Time(), t = time * mat(EyeballTwitchSpeed);
        float mask = d4SampleWith(worldDyeMask, variationSampler, i.texcoord9().xy).x;
        float2 dir = d4Sample(worldDyeMask, i.texcoord12().xy).yz - 0.5;
        float hash = actorHash(mask);
        float phase = mask + t * 2.0;
        float hi = (min(max(sin(phase), -1.0), 1.0) + 1.0) * 0.075000003 + 0.150000006;
        float lo = (min(max(cos(phase), -1.0), 1.0) + 1.0) * 0.075000003 + -0.300000012;
        float a = min(max(sin((min(max(mask * 2.0, 0.0), 1.0) + 2.0) * t), lo), hi);
        float b = min(max(cos((t * 4.0) * hash), lo), hi);
        float c = cos(t * 150.0), s = sin(t * 150.0);
        float q = (min(max(cos(mask * t), -1.0), 1.0) + 1.0) * 0.0599999987 + -0.0599999987;
        float k = 0.0399999991 - min(max(phase, 0.0), 2.0) * asfloat(0x3BF5C28Eu);
        float m = abs(a) / hi;
        float2 uv = i.texcoord10().zw;
        float2 twitch = float2((uv.x - ((dir.x * 0.0799999982) * q) * m) + (k * a + c * 0.000150000007) * mat(EyeballTwitchScale),
                               (uv.y - ((dir.y * -0.0799999982) * q) * m) + (k * b + (c + s) * 0.000150000007) * mat(EyeballTwitchScale));
        float twitched = float(sign(mask)), still = 1.0 - twitched;

        // The ghost noises around the bounds' axis; the seam-free gradient folds the angle.
        float3 p = liquidAxes(i.texcoord7().xyz);
        p = mat(InvertCylindricalUVs) > 0.5 ? -p : p;
        float3 lo3 = liquidAxes(d4BoundsMin().xyz), hi3 = liquidAxes(d4BoundsMax().xyz);
        float3 size = hi3 - lo3;
        float2 cyl = liquidCylinderUv(p, lo3, hi3);
        float f = frac(cyl.x);
        f = (f < 0.75 ? 0.0 : 1.0) * (f * -2.0 + 1.5) + f;
        f = (f > 0.25 ? 0.0 : 1.0) * (f * -2.0 + 0.5) + f;
        float2 dx = float2(d4DdxCoarse(f), d4DdxCoarse(cyl.y)), dy = float2(d4DdyCoarse(f), d4DdyCoarse(cyl.y));
        float2 warp = d4Sample(tex10, float2(cyl.x + time * 0.100000001, cyl.y - time * 0.0500000007)).xy * 0.800000012;
        float ghostA = tex42.SampleGrad(d4Sampler0, float2(cyl.x - time * 0.0500000007, cyl.y - time * 0.0500000007), dx, dy).x;
        float2 at = float2(ceil(max(size.x, size.y)) * cyl.x - time * 0.100000001 + warp.x,
                           cyl.y * size.z - time * 0.100000001 + warp.y);
        float ghost = exp2(log2(ghostA) * 3.0) + tex42.SampleGrad(d4Sampler0, at, dx, dy).x;

        // The view's angle to the object's position (scaled by the bounds) steers a noise.
        float3 rawSize = d4BoundsMax().xyz - d4BoundsMin().xyz;
        float angle = acos(normalize(mul((float3x3)d4View(), i.texcoord7().xyz / rawSize)).z) * asfloat(0x3EA2F982u);
        float2 toward = normalize(mul((float3x3)d4View(), i.texcoord7().xyz)).xy;
        float2 noiseUv = (min(max((angle * toward) * rsqrt(dot(toward, toward)), -1.0), 1.0) + 1.0) * 2.5;
        float n = tex159.SampleBias(d4Sampler0, float2(noiseUv.x, noiseUv.y + time * 0.0500000007), gStatic[107].w + 1.0).x;

        float3 view = normalize(normalize(-i.viewPosition()));
        float rim = pow(1.0 - abs(dot(view, normalize(i.viewNormal()))), mat(GhostEmissiveFresnelPower));
        rim = saturate((rim * 0.600000024) * (min(max(n, 0.0), 1.0) * 0.5 + 0.5));
        float glow = saturate(mat(EmissiveMultiplier) * ghost + rim);
        float lit = (n * n) * ghost + rim;
        float rampAt = d4Sample(tex197, warp + noiseUv).x + lit;
        float3 ramp = d4SampleWith(tex193, rampSampler, float2(rampAt, rampAt)).rgb;

        float3 color = d4Sample(albedo, twitch).rgb * twitched + d4Sample(albedo, uv).rgb * still;
        float3 hsv = d4RgbToHsv(color);
        float v2 = hsv.z * hsv.z;
        float hue = d4RgbToHsv(float3(v2 * 0.0343029983 + 0.0134730004, v2 * 0.0361739993 + 0.0220129993,
                                      v2 * 5.70000011e-05)).x;
        float3 tinted = d4HsvToRgb(float3(hue, hsv.y, min(max(hsv.z, 0.0), 1.0) * 0.899999976 + 0.100000001));
        float3 glowColor = float3(glow * 0.391890019 + 0.0179360006, glow * 0.518047988 + 0.481952012,
                                  0.0986889973 - glow * 0.0986889973);

        float3 n2 = d4UnpackNormal(d4Sample(normal, twitch).xy), n1 = d4UnpackNormal(d4Sample(normal, i.texcoord11().zw).xy);
        float emission = d4Sample(tex86, twitch).x * twitched + d4Sample(tex86, i.texcoord8().xy).x * still;

        D4Surface o;
        o.albedo = lerp(tinted, lerp(ramp, glowColor, n), saturate(lit));
        o.roughness = d4Sample(roughness, twitch).x * twitched + d4Sample(roughness, i.texcoord8().xy).x * still;
        o.metal = d4EncodeMetal(d4Sample(metal, i.texcoord10().xy).x);
        o.ao = d4Sample(ao, i.texcoord11().xy).x;
        o.normal = n2 * twitched + n1 * still;
        o.emission = d4Unexposed(mat(EmissiveMultiplier) * emission);
        o.coverage = 1.0;
        o.alpha = 1.0;
        return o;
    }
};
