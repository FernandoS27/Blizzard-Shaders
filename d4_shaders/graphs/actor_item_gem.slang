// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' flowing gems (`item_opaque_flowGem` and its alpha test): two bump-offset
// noises, distorted, read a colour gradient that lights the gem with a translucent
// fresnel, fading along the height; the item's hit flash, highlight and PvP after.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex rows of the emissive colour map's transform and of the distortion map's.
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif
#ifndef D4_MATTEX_GEM_DISTORTION
#define D4_MATTEX_GEM_DISTORTION 0
#endif

/// The flowing gem's noise: two noises (@p uvN1 and @p uvN2, the bases of their UVs),
/// distorted by 105 (at @p uvD), each offset along the view by the bump height.
float flowGemNoise(float2 uvD, float2 uvN1b, float2 uvN2b, float3 p, float3 g, float4 t, float gDotV)
{
    float2 d = d4SampleWith(tex105, uvNoiseSampler, d4MatTexTransform(D4_MATTEX_GEM_DISTORTION, uvD)).xy * 2.0 - 1.0;
    float3 vdRaw = -p;
    float facing = (exp2(log2(1.0 - gDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
    float2 lean = float2((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength),
                         (mat(UVDistortion1VStrength) * d.y) * mat(UVDistortionGlobalStrength));
    float h5 = mat(BumpHeight) - 0.5;
    float o2 = h5 * (mat(Noise2BumpOffset) * facing), o1 = h5 * (mat(Noise1BumpOffset) * facing);
    float3 cr = float3(g.y * t.z - g.z * t.y, g.z * t.x - g.x * t.z, g.x * t.y - g.y * t.x);
    float tx = mad(t.z, vdRaw.z, mad(t.y, vdRaw.y, t.x * vdRaw.x));
    float ty = mad(cr.z * t.w, vdRaw.z, mad(cr.y * t.w, vdRaw.y, (t.w * vdRaw.x) * cr.x));
    float tz = mad(g.z, vdRaw.z, mad(g.y, vdRaw.y, g.x * vdRaw.x));
    float rs = rsqrt(dot(float3(tx, ty, tz), float3(tx, ty, tz)));
    float2 uvN2 = float2((uvN2b.x + mat(UVDistortionNoise4Strength) * lean.x) + (o2 * tx) * rs,
                         (uvN2b.y + mat(UVDistortionNoise4Strength) * lean.y) - (o2 * ty) * rs);
    float2 uvN1 = float2((mat(UVDistortionNoise3Strength) * lean.x + uvN1b.x) + (o1 * tx) * rs,
                         (mat(UVDistortionNoise3Strength) * lean.y + uvN1b.y) - (o1 * ty) * rs);
    return saturate((d4SampleWith(tex100, uvNoiseSampler, uvN2).x * mat(AlphaNoiseMultiplier)) *
                    d4SampleWith(tex99, uvNoiseSampler, uvN1).x);
}

/// The gem's colour gradient by its noise, in the flow's area: up from the start height
/// over the range.
float3 flowGemGradient(float alphaNoise, float4 obj)
{
    float flow = saturate(mat(FlowPositionRange) - abs(obj.z - mat(EnvStartPositionZ))) / mat(FlowPositionRange);
    float area = mat(FlowGemEnableAreaControl) > 0.5 ? saturate(flow / ((1.0 - flow) * 3.0 + 1.0)) : 1.0;
    return area * saturate(d4Sample(tex11, float2(alphaNoise, mat(ColorGradientV))).xyz);
}

/// The gem over the albedo where its mask is: the gradient, and the translucency map by
/// the fresnel.
float3 flowGemBase(float3 albedo, float gemMask, float3 grad, float translucency, float fresnel)
{
    float3 trans = (translucency * fresnel) * mat(GemTranslucencyColor).xyz * mat(TranslucencyAlbedoMultiplier);
    float3 gem = saturate((mat(ColorIntensity) * albedo + trans) + mat(ColorNoiseMultiplier) * grad);
    return lerp(albedo, gem, gemMask);
}

/// Metal and albedo in TEXCOORD10, AO and the normal in 11, the noises' UVs in 12, the
/// coverage and emissive map in 13, the distortion and translucency in 14, the emissive
/// colour and the gem mask in 15.
public struct ItemFlowGem : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent(), obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float2 bounds = float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2));
        bool uvSets = mat(FlowGemUVMethod) == 1.0;

        float3 vd = normalize(-p), v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float alphaNoise = flowGemNoise(uvSets ? i.texcoord14().xy : bounds, uvSets ? i.texcoord12().xy : bounds,
                                        uvSets ? i.texcoord12().zw : bounds, p, g, t, gDotV);
        float2 nb = d4Sample(normal, i.texcoord11().zw).xy * 2.0 - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        float3 nfin = normalize(nv);
        float twoSided = mat(FresnelDoubleSided);
        float fresnel = d4ActorFresnel(dot(v, nfin), twoSided, mat(FresnelPower), mat(FresnelSlope));

        // The gem: the gradient by the noise, the translucency by the fresnel, over the albedo where masked.
        float3 grad = flowGemGradient(alphaNoise, obj);
        float4 albedoMap = d4Sample(albedo, i.texcoord10().zw);
        float gemMask = d4Sample(tex93, i.texcoord15().zw).x;
        float3 base = flowGemBase(albedoMap.xyz, gemMask, grad, d4Sample(tex203, i.texcoord14().zw).x, fresnel);

        // Emission: the mask with the gradient added, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord9().xy : uv0;
        float mask = (mat(EmissiveAddMultiplier) * grad.x) * gemMask + d4Sample(tex86, uvEm).x;
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord13().zw).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? bounds : i.texcoord15().xy;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float highlightFresnel = exp2(log2(1.0 - gDotV) * hf.y);
        float metalMap = d4Sample(metal, i.texcoord10().xy).x;
        float metalness = metalMap - metalMap * blood;
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float4 over = d4ActorOverrideColor();

        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float emission = ((((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                               (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                           glow) +
                          proximity * flashBoosted +
                          d4LumaRec709(d4HighlightColor()) * highlightFresnel) /
                         d4Exposure(tex151, exposureSampler);
        float3 lit = ((((tinted - color) + (flashColor - tinted) * flashMix) * proximity) + color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));

        D4ActorSurface s;
        s.metal = saturate(metalness * 1.20000005);
        s.albedo = lerp(lit, float3(0.5, 0.00999999978, 0.00999999978), pvp);
        s.roughness = lerp(d4Sample(roughness, uv0).x, 0.100000001, blood) * (wet * (metalness * 0.180000007 - 0.600000024) + 1.0);
        s.ao = d4Sample(ao, i.texcoord11().xy).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (mat(PvPGlowIntensity) * rim2) * d4PvpTint() + emission;
        s.visible = d4Sample(tex87, i.texcoord13().xy).x * i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
