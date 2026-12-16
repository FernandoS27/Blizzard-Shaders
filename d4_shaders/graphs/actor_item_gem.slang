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

/// The flowing gem's noise: two noises (@p uvNoise1Base and @p uvNoise2Base, the bases of their UVs),
/// distorted by 105 (at @p uvDistort), each offset along the view by the bump height.
float flowGemNoise(float2 uvDistort, float2 uvNoise1Base, float2 uvNoise2Base, float3 viewPos, float3 geomNormal,
                   float4 tangent, float gDotV)
{
    float2 distortion =
        d4SampleWith(tex105, uvNoiseSampler, d4MatTexTransform(D4_MATTEX_GEM_DISTORTION, uvDistort)).xy * 2.0 - 1.0;
    float facing = (exp2(log2(1.0 - gDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
    float2 lean = float2((mat(UVDistortion1UStrength) * distortion.x) * mat(UVDistortionGlobalStrength),
                         (mat(UVDistortion1VStrength) * distortion.y) * mat(UVDistortionGlobalStrength));
    float bump = mat(BumpHeight) - 0.5;
    float offset2 = bump * (mat(Noise2BumpOffset) * facing), offset1 = bump * (mat(Noise1BumpOffset) * facing);
    float3 tanView = d4TangentView(-viewPos, geomNormal, tangent);
    float invLenView = rsqrt(dot(tanView, tanView));
    float2 uvNoise2 = float2((uvNoise2Base.x + mat(UVDistortionNoise4Strength) * lean.x) + (offset2 * tanView.x) * invLenView,
                             (uvNoise2Base.y + mat(UVDistortionNoise4Strength) * lean.y) - (offset2 * tanView.y) * invLenView);
    float2 uvNoise1 = float2((mat(UVDistortionNoise3Strength) * lean.x + uvNoise1Base.x) + (offset1 * tanView.x) * invLenView,
                             (mat(UVDistortionNoise3Strength) * lean.y + uvNoise1Base.y) - (offset1 * tanView.y) * invLenView);
    return saturate((d4SampleWith(tex100, uvNoiseSampler, uvNoise2).x * mat(AlphaNoiseMultiplier)) *
                    d4SampleWith(tex99, uvNoiseSampler, uvNoise1).x);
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
float3 flowGemBase(float3 albedo, float gemMask, float3 gradient, float translucency, float fresnel)
{
    float3 transColor = (translucency * fresnel) * mat(GemTranslucencyColor).xyz * mat(TranslucencyAlbedoMultiplier);
    float3 gem = saturate((mat(ColorIntensity) * albedo + transColor) + mat(ColorNoiseMultiplier) * gradient);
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

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(d4UnpackNormal(d4Sample(normal, i.texcoord11().zw).xy), tbn);

        float flash = d4HitFlashFresnel(nv, g, vd);

        float3 nvUnit = normalize(nv);
        float twoSided = mat(FresnelDoubleSided);
        float fresnel = d4ActorFresnel(dot(v, nvUnit), twoSided, mat(FresnelPower), mat(FresnelSlope));

        // The gem: the gradient by the noise, the translucency by the fresnel, over the albedo where masked.
        float3 gradient = flowGemGradient(alphaNoise, obj);
        float4 albedoMap = d4Sample(albedo, i.texcoord10().zw);
        float gemMask = d4Sample(tex93, i.texcoord15().zw).x;
        float3 base = flowGemBase(albedoMap.xyz, gemMask, gradient, d4Sample(tex203, i.texcoord14().zw).x, fresnel);

        // Emission: the mask with the gradient added, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord9().xy : uv0;
        float mask = (mat(EmissiveAddMultiplier) * gradient.x) * gemMask + d4Sample(tex86, uvEm).x;
        float emMap = d4ActorEmissiveMap(i.texcoord13().zw, gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? bounds : i.texcoord15().xy;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float highlightFresnel = d4Pow(1.0 - gDotV, hitFlash.y);
        float metalMap = d4Sample(metal, i.texcoord10().xy).x;
        float metalness = metalMap - metalMap * blood;
        float glow = d4ActorRimGlow(nvUnit, d4BoundsHeight(obj));
        float4 overrideColor = d4ActorOverrideColor();

        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = d4ItemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();
        float wet = d4ActorWetness();

        D4ActorSurface s;
        s.metal = d4BoostedMetal(metalness);
        s.albedo = d4PvpTinted(lit, pvp);
        s.roughness = d4BloodiedRoughness(d4Sample(roughness, uv0).x, blood) * d4WetRoughnessItem(metalness, wet);
        s.ao = d4Sample(ao, i.texcoord11().xy).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (mat(PvPGlowIntensity) * rimSq) * d4PvpTint() + emission;
        s.visible = d4Sample(tex87, i.texcoord13().xy).x * i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
