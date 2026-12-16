// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' flowing gems (`item_opaque_flowGem` and its alpha test): two bump-offset
// noises, distorted, read a colour gradient that lights the gem with a translucent
// fresnel, fading along the height; the item's hit flash, highlight and PvP after.

implementing d4_shaders;
using namespace diablo4;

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
        sampleMapWith(tex105, uvNoiseSampler, matTexTransform(D4_MATTEX_GEM_DISTORTION, uvDistort)).xy * 2.0 - 1.0;
    float facing = (exp2(log2(1.0 - gDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
    float2 lean = float2((mat(UVDistortion1UStrength) * distortion.x) * mat(UVDistortionGlobalStrength),
                         (mat(UVDistortion1VStrength) * distortion.y) * mat(UVDistortionGlobalStrength));
    float bump = mat(BumpHeight) - 0.5;
    float offset2 = bump * (mat(Noise2BumpOffset) * facing), offset1 = bump * (mat(Noise1BumpOffset) * facing);
    float3 tanView = tangentView(-viewPos, geomNormal, tangent);
    float invLenView = rsqrt(dot(tanView, tanView));
    float2 uvNoise2 = float2((uvNoise2Base.x + mat(UVDistortionNoise4Strength) * lean.x) + (offset2 * tanView.x) * invLenView,
                             (uvNoise2Base.y + mat(UVDistortionNoise4Strength) * lean.y) - (offset2 * tanView.y) * invLenView);
    float2 uvNoise1 = float2((mat(UVDistortionNoise3Strength) * lean.x + uvNoise1Base.x) + (offset1 * tanView.x) * invLenView,
                             (mat(UVDistortionNoise3Strength) * lean.y + uvNoise1Base.y) - (offset1 * tanView.y) * invLenView);
    return saturate((sampleMapWith(tex100, uvNoiseSampler, uvNoise2).x * mat(AlphaNoiseMultiplier)) *
                    sampleMapWith(tex99, uvNoiseSampler, uvNoise1).x);
}

/// The gem's colour gradient by its noise, in the flow's area: up from the start height
/// over the range.
float3 flowGemGradient(float alphaNoise, float4 obj)
{
    float flow = saturate(mat(FlowPositionRange) - abs(obj.z - mat(EnvStartPositionZ))) / mat(FlowPositionRange);
    float area = mat(FlowGemEnableAreaControl) > 0.5 ? saturate(flow / ((1.0 - flow) * 3.0 + 1.0)) : 1.0;
    return area * saturate(sampleMap(tex11, float2(alphaNoise, mat(ColorGradientV))).xyz);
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
public struct ItemFlowGem : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent(), objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;
        float2 bounds = actor::boundsCylinderUv(objectPos);
        bool uvSets = mat(FlowGemUVMethod) == GemUv.UvSets;

        float3 viewDir = normalize(-viewPos), viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float alphaNoise = flowGemNoise(uvSets ? i.texcoord14().xy : bounds, uvSets ? i.texcoord12().xy : bounds,
                                        uvSets ? i.texcoord12().zw : bounds, viewPos, geomNormal, tangent, gDotV);

        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(unpackNormal(sampleMap(normal, i.texcoord11().zw).xy), tbn);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        float3 unitViewNormal = normalize(viewNormal);
        float twoSided = mat(FresnelDoubleSided);
        float fresnel = actor::fresnel(dot(viewVec, unitViewNormal), twoSided, mat(FresnelPower), mat(FresnelSlope));

        // The gem: the gradient by the noise, the translucency by the fresnel, over the albedo where masked.
        float3 gradient = flowGemGradient(alphaNoise, objectPos);
        float4 albedoMap = sampleMap(albedo, i.texcoord10().zw);
        float gemMask = sampleMap(tex93, i.texcoord15().zw).x;
        float3 base = flowGemBase(albedoMap.xyz, gemMask, gradient, sampleMap(tex203, i.texcoord14().zw).x, fresnel);

        // Emission: the mask with the gradient added, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord9().xy : uv0;
        float mask = (mat(EmissiveAddMultiplier) * gradient.x) * gemMask + sampleMap(tex86, uvEm).x;
        float emMap = actor::emissiveMap(i.texcoord13().zw, gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? bounds : i.texcoord15().xy;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? sampleMap(tex11, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, i.texcoord10().xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        float3 color = lerp(base, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(sampleMap(roughness, uv0).x) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, i.texcoord11().xy).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (mat(PvPGlowIntensity) * rimSq) * actor::pvpTint() + emission;
        s.visible = sampleMap(tex87, i.texcoord13().xy).x * i.color0().x >= ditherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
