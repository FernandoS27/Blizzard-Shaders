// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' celestial hair (`mount_hair_celestial`): the mount hair's strands with a
// night sky in them. A nebula, distorted on screen and parallaxed by the view, and stars
// brighten the strands and light them; a distorted noise and the nebula thin the
// coverage, which the exposure scales between two alphas.

#include "prelude.slangh"

/// The sky's parallax depth, the alpha's floor.
static const float kCelestialSkyDepth = 1.5;
static const float kCelestialAlphaFloor = 0.01;

struct MountHairCelestialUvs
{
    float vertexMask, nebulaDepth;
    float2 ao, noise, normal, hairNoise, emissiveMask, skyMask, star, distortion, starMask, emissiveColor;
    float2 roughness;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), ao, noise);
        split(i.texcoord12(), normal, hairNoise);
        split(i.texcoord13(), emissiveMask, skyMask);
        split(i.texcoord14(), star, distortion);
        split(i.texcoord15(), starMask, emissiveColor);
        roughness = i.texcoord16().xy;
        nebulaDepth = i.texcoord17().x;
    }
};

/// The normal on TEXCOORD12's xy, AO and the noise in 11, the emissive mask and the
/// nebula's alpha mask in 13, the stars on 14's xy and the alpha noise's distortion on
/// its zw, the stars' mask and the emissive colour in 15, the roughness on 16's xy, the
/// sky's depth on 17's x.
public struct MountHairCelestial : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        MountHairCelestialUvs uv = MountHairCelestialUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        // The sky's UVs: the pixel on screen, the nebula's distorted and parallaxed by the
        // tangent-space view.
        float2 screen = scene::screenFromPixel(i.position().xy);
        float2 distort = sampleMap(actor::distortionMap, matTexTransform(D4_MATTEX_HAIR_SKY_DISTORTION, screen)).xy;
        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 toEye = -px.viewPos;
        float3 tanView = tangentView(toEye, px.geomNormal, tangent);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float kN = saturate(uv.nebulaDepth) * mat(CelestialNebularBumpOffset);
        float2 uvNebula = matTexTransform(D4_MATTEX_HAIR_NEBULA, mat(UVDistortionColorStrength) * distort + screen) +
                          float2(((kN * -kCelestialSkyDepth) * tanView.x) * invViewLen,
                                 ((kN * kCelestialSkyDepth) * tanView.y) * invViewLen);
        float2 noiseD = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, uv.distortion).xy);
        float2 uvNoise = matTexTransform(D4_MATTEX_HAIR_NOISE, float2(mat(UVDistortion1UStrength) * noiseD.x,
                                                                        mat(UVDistortion1VStrength) * noiseD.y) +
                                                                     uv.hairNoise);

        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        float grad = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float3 stars = sampleMap(actor::starMap, uv.star).xyz *
                       sampleMap(actor::starMaskMap, uv.starMask).x;
        float nebula = sampleMap(emissiveMaskMap, uvNebula).x;
        float noise = actor::skyNoiseMap.SampleGrad(d4Sampler0, uvNoise, ddxCoarse(uvNoise), float2(0.0, 0.0)).x *
                      mat(AlphaNoiseMultiplier);
        float4 albedoMap = sampleMap(albedo, px.uv0.xy);

        // The strands brightened by the nebula and the stars, which light the emissive mask.
        float3 strands = albedoMap.xyz * hair;
        float emMask = (mat(CelestialStarEmissiveIntensity) * stars.x + nebula *
                        mat(CelestialNebularEmissiveMultiplier)) +
                       sampleMap(emissiveMaskMap, uv.emissiveMask).x;
        float3 color = lerp((strands * nebula + strands) + mat(CelestialStarColorIntensity) * stars,
                            hairEmissiveColor(uv.emissiveColor), mat(HairEmissiveColorLerp) * emMask);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        // Held off by row 59's x, as the NPCs' hair.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));

        // Coverage: the albedo's alpha toward 1 by its influence, times the noise and the
        // nebula less the noise under the mask; scaled between the alphas by the exposure.
        float coverage = mat(AlphaTextureInfluence) * (albedoMap.w * i.color0().x - 1.0) + 1.0;
        float sky = (noise + nebula) - sampleMap(actor::skyMaskMap, uv.skyMask).x * noise;
        float ev = exposureLevel(viewExposure());
        float evAlpha = (mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha);
        float alpha = min(max((mat(AlphaMultipler) * saturate(coverage * sky)) * evAlpha, kCelestialAlphaFloor), 1.0);

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        float rough = hairRoughness(sampleMap(roughness, uv.roughness).x);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(rough));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, npcHairEmissive(emMask) + rim.glow);
        h.surface.visible = true;
        h.surface.alpha = hairDither(alpha * saturate(abs(dot(px.viewDir, px.geomNormal)) * kHairEdgeSharpness),
                                     i.position().xy);
        float hn = hairNoise(uv.noise);
        h.strand = hairTangentStrand(hairStrandWeightsUnflowed(hn), tangent, bitangent);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
