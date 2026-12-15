// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `HollowSwarmerSeed_sdr`: a seed that hatches. Its age (TEXCOORD9.x, 1 new) flattens
// a pulsing, distorted shell normal toward a second one; a fresnel-ringed emissive
// map glows as it ages, and a bump map with the death value fades it out. Constant
// roughness, no metal.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct HollowSwarmerSeed : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float4 uvA = i.texcoord12(), uvB = i.texcoord13();

        // The age, its square and the distortion of the shell's UV, pushed by a pulse.
        float2 d = d4Sample(tex105, uvB.xy).xy - 0.5;
        float age = 1.0 - i.texcoord9().x;
        float age2 = age * age;
        float pulse = sin(d4Time() * 5.0) + 1.0;
        float fade = saturate(age * 4.0 * ceil(i.texcoord9().x));
        float method = mat(ZSwitchActorFresnelAlphaMethod) == 0.0 ? 1.0 : uvB.z;
        float k = age2 * asfloat(0x3E23D70Bu);
        float2 uvShell = float2((k * d.x + uvA.z) + pulse * 0.00999999978, k * d.y + uvA.w);
        float w = abs(method) * fade;
        float m = saturate(w + 0.5);

        // The shell's normal flattened by the age, the inner one by m, the shell over it by w.
        float2 na = d4Sample(tex48, uvShell).xy * 2.0 - 1.0;
        float za = sqrt(max(1.0 - na.x * na.x - na.y * na.y, 0.0));
        float2 nb = d4Sample(tex47, uvA.xy).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 a = float3(na.x - na.x * age2, na.y - na.y * age2, (1.0 - za) * age2 + za);
        float3 b = float3(nb.x - nb.x * m, nb.y - nb.y * m, (1.0 - zb) * m + zb);
        float3 c = (a - b) * w + b;
        float3 n = c * rsqrt(dot(c, c));

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);
        // The hit flash's normal takes the frame twice, as the program does.
        float3 nv2 = mul(nv, tbn);
        float bump = d4Sample(tex202, uvShell).x;

        float3 hn = float3(nv2.z * g.x + nv2.x * g.z, nv2.z * g.y + nv2.y * g.z, nv2.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float3 vd = normalize(-p);
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The glow: the age and the bump's hollows, and the emissive map to a pulsing power.
        float glowSum = saturate(1.0 - exp2(log2(bump) * 0.5)) + saturate(age2);
        float emis = d4Sample(tex201, float2(d.x * 0.400000006 + uvB.w, d.y * 0.400000006 + i.texcoord14().x)).x;
        float emisPow = exp2(log2(emis) * (pulse * 0.200000003 + 0.5));
        float strength = saturate(exp2(log2(glowSum) * 4.0) * 5.0) * ((emisPow - 1.0) * mat(RevealEmissiveMask) + 1.0);
        float rim = 1.0 - abs((abs(dot(nv, vd)) - 0.5) * 5.0);
        float fresnel = saturate(exp2(log2(rim) * mat(FresnelPower)));

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;

        // The colour: the emissive colour over the global tint, the fresnel colour, blood.
        float shellMask = 1.0 - i.texcoord3().x;
        float tintLerp = saturate(saturate(glowSum) * w + shellMask);
        float3 color = lerp(mat(ColorGlobalTint).xyz, saturate(mat(EmissiveColor).xyz * strength + shellMask), tintLerp);
        color = saturate(lerp(color, mat(FresnelColor).xyz, fresnel * mat(FresnelStrength)));
        color = lerp(color, mat(BloodColor).xyz, blood);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * (1.0 - wet * 0.389999986);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float3 v = normalize(vd);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));

        float alive = 1.0 - mat(DeathValue);
        float emissive = ((alive * alive) * saturate(shellMask + exp2(log2(strength)) * w)) *
                         (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017);
        float coverage = (bump - 1.0) + alive * 2.0;

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = (1.0 - wet * 0.360000014) * (0.300000012 - blood * asfloat(0x3E4CCCCEu));
        s.metal = 0.0;
        s.ao = mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), emissive + proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = coverage * i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = coverage;
        return s;
    }
};
