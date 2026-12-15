// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The malignant boss's tubes (`boss_malignantTube_vertanim_opaque` and its alpha test):
// the vampire's tint layer, the emissive map coloured through a gradient and broken by
// a noise; no rim glow or override colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Metal and albedo in TEXCOORD11, the normal in 12's zw, the translucency in 14's zw,
/// the emissive map and its noise in 15, the subsurface mask in 18's zw, AO in 19's xy.
public struct MalignantTubeLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord11().xy;
        u.albedo = i.texcoord11().zw;
        u.normal = i.texcoord12().zw;
        u.translucency = i.texcoord14().zw;
        u.emissive = i.texcoord15().xy;
        u.subsurface = i.texcoord18().zw;
        u.ao = i.texcoord19().xy;
        return u;
    }
};

public struct MalignantTube : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = MalignantTubeLayout.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();

        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float3 n = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Where the albedo takes the tint colour: the tint map, or the masked second layer.
        float2 uvTint = mat(ZSwitchUVsetsColor1) == 1.0 ? i.texcoord17().zw : i.texcoord16().zw;
        float2 uvLayer = mat(ZSwitchUVsetsEmissive1) == 1.0 ? i.texcoord16().xy : i.texcoord15().xy;
        float2 uvMask = mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord20().xy : i.texcoord19().zw;
        float tintMap = saturate(d4SampleWith(tex11, dissolveSampler, uvTint).x * mat(ColorTintIntensity));
        float mask = d4SampleWith(tex86, dissolveSampler, uvMask).x;
        float tint = (max(tintMap, mask * d4SampleWith(tex201, dissolveSampler, uvLayer).x) * mask) * mat(EmissiveToAlbedoLerp);

        // The emissive map, its fresnel flipped where the material asks, through the gradient.
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x *
                      (saturate(ceil(mat(FresnelInverseEmissive))) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float3 gradient = d4Sample(tex92, float2(saturate(emMap), mat(ColorGradientV))).xyz;
        float noise = d4SampleWith(tex202, dissolveSampler, i.texcoord15().zw).x;
        float emLerp = saturate(mat(EmissiveGradientMultiplier) * emMap) * noise;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, mat(ColorTint).xyz, tint);
        color = lerp(color, gradient * mat(EmissiveColor).xyz, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float glow = d4SampleWith(tex86, dissolveSampler, i.texcoord19().zw).x + (noise * emMap) * mat(EmissiveMultiplier);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(max(d4Sample(roughness, i.texcoord20().zw).x, tint), 0.100000001, blood) *
                      (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) * glow + proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
