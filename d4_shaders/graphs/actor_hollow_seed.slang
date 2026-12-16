// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `HollowSwarmerSeed_sdr`: a seed that hatches. Its age (TEXCOORD9.x, 1 new) flattens
// a pulsing, distorted shell normal toward a second one; a fresnel-ringed emissive
// map glows as it ages, and a bump map with the death value fades it out. Constant
// roughness, no metal.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct HollowSwarmerSeed : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float4 uvA = i.texcoord12(), uvB = i.texcoord13();

        // The age, its square and the distortion of the shell's UV, pushed by a pulse.
        float2 distortXy = sampleMap(tex105, uvB.xy).xy - 0.5;
        float age = 1.0 - i.texcoord9().x;
        float ageSq = age * age;
        float pulse = sin(scene::time() * 5.0) + 1.0;
        float fade = saturate(age * 4.0 * ceil(i.texcoord9().x));
        float method = mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : uvB.z;
        float distortAmount = ageSq * asfloat(0x3E23D70Bu);
        float2 uvShell = float2((distortAmount * distortXy.x + uvA.z) + pulse * 0.00999999978,
                                distortAmount * distortXy.y + uvA.w);
        float shellWeight = abs(method) * fade;
        float innerFlatten = saturate(shellWeight + 0.5);

        // The shell's normal flattened by the age, the inner one by innerFlatten, the shell over it by shellWeight.
        float2 shellXy = sampleMap(tex48, uvShell).xy * 2.0 - 1.0;
        float shellZ = normalZ(shellXy);
        float2 innerXy = sampleMap(tex47, uvA.xy).xy * 2.0 - 1.0;
        float innerZ = normalZ(innerXy);
        float3 shellN = float3(shellXy.x - shellXy.x * ageSq, shellXy.y - shellXy.y * ageSq, (1.0 - shellZ) * ageSq + shellZ);
        float3 innerN = float3(innerXy.x - innerXy.x * innerFlatten, innerXy.y - innerXy.y * innerFlatten,
                               (1.0 - innerZ) * innerFlatten + innerZ);
        float3 blended = (shellN - innerN) * shellWeight + innerN;
        float3 n = blended * rsqrt(dot(blended, blended));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);
        // The hit flash's normal takes the frame twice, as the program does.
        float3 nvTwice = mul(viewNormal, tbn);
        float bump = sampleMap(tex202, uvShell).x;

        float3 viewDir = normalize(-viewPos);
        float flash = actor::hitFlashFresnel(nvTwice, geomNormal, viewDir);

        // The glow: the age and the bump's hollows, and the emissive map to a pulsing power.
        float glowSum = saturate(1.0 - powExp2(bump, 0.5)) + saturate(ageSq);
        float emMap = sampleMap(tex201, float2(distortXy.x * 0.400000006 + uvB.w, distortXy.y * 0.400000006 + i.texcoord14().x)).x;
        float emPulsed = powExp2(emMap, (pulse * 0.200000003 + 0.5));
        float strength = saturate(powExp2(glowSum, 4.0) * 5.0) * ((emPulsed - 1.0) * mat(RevealEmissiveMask) + 1.0);
        float rim = 1.0 - abs((abs(dot(viewNormal, viewDir)) - 0.5) * 5.0);
        float fresnel = saturate(powExp2(rim, mat(FresnelPower)));

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        // The colour: the emissive colour over the global tint, the fresnel colour, blood.
        float shellMask = 1.0 - i.texcoord3().x;
        float tintLerp = saturate(saturate(glowSum) * shellWeight + shellMask);
        float3 color = lerp(mat(ColorGlobalTint).xyz, saturate(mat(EmissiveColor).xyz * strength + shellMask), tintLerp);
        color = saturate(lerp(color, mat(FresnelColor).xyz, fresnel * mat(FresnelStrength)));
        color = blood.albedo(color);
        float wet = actor::wetness();
        color = hit.over(color) * (1.0 - wet * 0.389999986);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float3 viewVec = normalize(viewDir);
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));

        float alive = 1.0 - mat(DeathValue);
        float emissive = ((alive * alive) * saturate(shellMask + exp2(log2(strength)) * shellWeight)) *
                         blood.emissionScale();
        float coverage = (bump - 1.0) + alive * 2.0;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = (1.0 - wet * 0.360000014) * (0.300000012 - blood.cover * asfloat(0x3E4CCCCEu));
        s.metal = 0.0;
        s.ao = mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), emissive + hit.emission()) /
                     readExposure(tex151, exposureSampler);
        s.visible = coverage * i.color0().x >= ditherThreshold(i.position().xy);
        s.alpha = coverage;
        return s;
    }
};
