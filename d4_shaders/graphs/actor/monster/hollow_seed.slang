// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `HollowSwarmerSeed_sdr`: a seed that hatches. Its age (TEXCOORD9.x, 1 new) flattens
// a pulsing, distorted shell normal toward a second one; a fresnel-ringed emissive
// map glows as it ages, and a bump map with the death value fades it out. Constant
// roughness, no metal.

#include "prelude.slangh"

/// The seed's pulse rate, its fade's pace, the shell's distortion (0.16 folded), the pulse's
/// push, the emissive map's distortion, the pulse on its power, the glow's power and gain,
/// the rim's sharpness, and the wet's darkening, smoothing and roughness (0.2 folded).
static const float kSeedPulseRate = 5.0;
static const float kSeedFadePace = 4.0;
static const float kSeedDistortion = asfloat(0x3E23D70Bu);
static const float kSeedPulsePush = 0.01;
static const float kSeedEmissiveDistortion = 0.4;
static const float kSeedPulsePower = 0.2;
static const float kSeedGlowPower = 4.0;
static const float kSeedGlowGain = 5.0;
static const float kSeedRimSharpness = 5.0;
static const float kSeedWetDarkening = 0.39;
static const float kSeedWetSmoothing = 0.36;
static const float kSeedRoughness = 0.3;
static const float kSeedBloodRoughness = asfloat(0x3E4CCCCEu);

struct HollowSwarmerSeedUvs
{
    float shellMask, fresnelAlpha, emissiveU, emissiveV;
    float2 innerNormal, shell, distortion;
    [ForceInline] __init(Interpolants i)
    {
        shellMask = i.texcoord3().x;
        split(i.texcoord12(), innerNormal, shell);
        distortion = i.texcoord13().xy;
        fresnelAlpha = i.texcoord13().z;
        emissiveU = i.texcoord13().w;
        emissiveV = i.texcoord14().x;
    }
};

public struct HollowSwarmerSeed : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HollowSwarmerSeedUvs uv = HollowSwarmerSeedUvs(i);
        actor::Pixel px = actor::Pixel(i);

        // The age, its square and the distortion of the shell's UV, pushed by a pulse.
        float2 distortXy = sampleMap(actor::distortionMap, uv.distortion).xy - 0.5;
        float age = 1.0 - px.uv0.z;
        float ageSq = age * age;
        float pulse = sin(scene::time() * kSeedPulseRate) + 1.0;
        float fade = saturate(age * kSeedFadePace * ceil(px.uv0.z));
        float method = mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : uv.fresnelAlpha;
        float distortAmount = ageSq * kSeedDistortion;
        float2 uvShell = float2((distortAmount * distortXy.x + uv.shell.x) + pulse * kSeedPulsePush,
                                distortAmount * distortXy.y + uv.shell.y);
        float shellWeight = abs(method) * fade;
        float innerFlatten = saturate(shellWeight + 0.5);

        // The shell's normal flattened by the age, the inner one by innerFlatten, the shell over it by shellWeight.
        float2 shellXy = toSigned(sampleMap(actor::shellNormalMap, uvShell).xy);
        float shellZ = normalZ(shellXy);
        float2 innerXy = toSigned(sampleMap(actor::innerNormalMap, uv.innerNormal).xy);
        float innerZ = normalZ(innerXy);
        float3 shellN = float3(shellXy.x - shellXy.x * ageSq, shellXy.y - shellXy.y * ageSq, (1.0 - shellZ) * ageSq +
                               shellZ);
        float3 innerN = float3(innerXy.x - innerXy.x * innerFlatten, innerXy.y - innerXy.y * innerFlatten,
                               (1.0 - innerZ) * innerFlatten + innerZ);
        float3 blended = (shellN - innerN) * shellWeight + innerN;
        float3 n = blended * rsqrt(dot(blended, blended));

        float3 viewNormal = mul(n, px.tbn);
        // The hit flash's normal takes the frame twice, as the program does.
        float3 nvTwice = mul(viewNormal, px.tbn);
        float bump = sampleMap(actor::shellBumpMap, uvShell).x;

        // The glow: the age and the bump's hollows, and the emissive map to a pulsing power.
        float glowSum = saturate(1.0 - powExp2(bump, 0.5)) + saturate(ageSq);
        float emMap = sampleMap(actor::emissiveTextureMap,
                                float2(distortXy.x * kSeedEmissiveDistortion + uv.emissiveU, distortXy.y *
                                       kSeedEmissiveDistortion + uv.emissiveV)).x;
        float emPulsed = powExp2(emMap, (pulse * kSeedPulsePower + 0.5));
        float strength = saturate(powExp2(glowSum, kSeedGlowPower) * kSeedGlowGain) *
                         ((emPulsed - 1.0) * mat(RevealEmissiveMask) + 1.0);
        float rim = 1.0 - abs((abs(dot(viewNormal, px.viewDir)) - 0.5) * kSeedRimSharpness);
        float fresnel = saturate(powExp2(rim, mat(FresnelPower)));

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(nvTwice);

        // The colour: the emissive colour over the global tint, the fresnel colour, blood.
        float shellMask = 1.0 - uv.shellMask;
        float tintLerp = saturate(saturate(glowSum) * shellWeight + shellMask);
        float3 color = lerp(mat(ColorGlobalTint).xyz, saturate(mat(EmissiveColor).xyz * strength + shellMask),
                            tintLerp);
        color = saturate(lerp(color, mat(FresnelColor).xyz, fresnel * mat(FresnelStrength)));
        color = blood.albedo(color);
        float wet = actor::wetness();
        color = hit.over(color) * (1.0 - wet * kSeedWetDarkening);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));

        float alive = 1.0 - mat(DeathValue);
        float emissive = ((alive * alive) * saturate(shellMask + exp2(log2(strength)) * shellWeight)) *
                         blood.emissionScale();
        float coverage = (bump - 1.0) + alive * 2.0;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = (1.0 - wet * kSeedWetSmoothing) * (kSeedRoughness - blood.cover * kSeedBloodRoughness);
        s.metal = 0.0;
        s.ao = mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, emissive + hit.emission());
        s.visible = coverage * i.color0().x >= ditherThreshold(i.position().xy);
        s.alpha = coverage;
        return s;
    }
};
