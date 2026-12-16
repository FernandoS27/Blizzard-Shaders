// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' celestial hair (`mount_hair_celestial`): the mount hair's strands with a
// night sky in them. A nebula, distorted on screen and parallaxed by the view, and stars
// brighten the strands and light them; a distorted noise and the nebula thin the
// coverage, which the exposure scales between two alphas.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex rows of the screen's distortion, the nebula's and the alpha noise's transforms.
#ifndef D4_MATTEX_HAIR_SKY_DISTORTION
#define D4_MATTEX_HAIR_SKY_DISTORTION 0
#endif
#ifndef D4_MATTEX_HAIR_NEBULA
#define D4_MATTEX_HAIR_NEBULA 0
#endif
#ifndef D4_MATTEX_HAIR_NOISE
#define D4_MATTEX_HAIR_NOISE 0
#endif

/// The normal on TEXCOORD12's xy, AO and the noise in 11, the emissive mask and the
/// nebula's alpha mask in 13, the stars on 14's xy and the alpha noise's distortion on
/// its zw, the stars' mask and the emissive colour in 15, the roughness on 16's xy, the
/// sky's depth on 17's x.
public struct MountHairCelestial : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        // The sky's UVs: the pixel on screen, the nebula's distorted and parallaxed by the
        // tangent-space view.
        float2 screen = (gStatic[47].xy * i.position().xy - gStatic[46].yw) / gStatic[46].xz;
        float2 distort = sampleMap(tex105, matTexTransform(D4_MATTEX_HAIR_SKY_DISTORTION, screen)).xy;
        float2 baseRaw = sampleMap(normal, i.texcoord12().xy).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 toEye = -viewPos;
        float3 tanView = tangentView(toEye, geomNormal, tangent);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float kN = saturate(i.texcoord17().x) * mat(CelestialNebularBumpOffset);
        float2 uvNebula = matTexTransform(D4_MATTEX_HAIR_NEBULA, mat(UVDistortionColorStrength) * distort + screen) +
                          float2(((kN * -1.5) * tanView.x) * invViewLen, ((kN * 1.5) * tanView.y) * invViewLen);
        float2 noiseD = sampleMapWith(tex105, uvNoiseSampler, i.texcoord14().zw).xy * 2.0 - 1.0;
        float2 uvNoise = matTexTransform(D4_MATTEX_HAIR_NOISE, float2(mat(UVDistortion1UStrength) * noiseD.x,
                                                                        mat(UVDistortion1VStrength) * noiseD.y) +
                                                                     i.texcoord12().zw);

        float ao = sampleMap(ao, i.texcoord11().xy).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0, ao, i.texcoord10().z));
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));

        float grad = sampleMap(tex96, uv0).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, smoothCurve(saturate((grad - 0.5) * 2.0)));
        float3 stars = sampleMap(tex201, i.texcoord14().xy).xyz * sampleMap(tex108, i.texcoord15().xy).x;
        float nebula = sampleMap(tex86, uvNebula).x;
        float noise = tex100.SampleGrad(d4Sampler0, uvNoise, ddxCoarse(uvNoise), float2(0.0, 0.0)).x *
                      mat(AlphaNoiseMultiplier);
        float4 albedoMap = sampleMap(albedo, uv0);

        // The strands brightened by the nebula and the stars, which light the emissive mask.
        float3 strands = albedoMap.xyz * hair;
        float emMask = (mat(CelestialStarEmissiveIntensity) * stars.x + nebula * mat(CelestialNebularEmissiveMultiplier)) +
                       sampleMap(tex86, i.texcoord13().xy).x;
        float3 color = lerp((strands * nebula + strands) + mat(CelestialStarColorIntensity) * stars,
                            hairEmissiveColor(i.texcoord15().zw), mat(HairEmissiveColorLerp) * emMask);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        // Held off by row 59's x, as the NPCs' hair.
        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));

        // Coverage: the albedo's alpha toward 1 by its influence, times the noise and the
        // nebula less the noise under the mask; scaled between the alphas by the exposure.
        float coverage = mat(AlphaTextureInfluence) * (albedoMap.w * i.color0().x - 1.0) + 1.0;
        float sky = (noise + nebula) - sampleMap(tex87, i.texcoord13().zw).x * noise;
        float ev = exposureLevel(readExposure(tex151, exposureSampler));
        float evAlpha = (mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha);
        float alpha = min(max((mat(AlphaMultipler) * saturate(coverage * sky)) * evAlpha, 0.00999999978), 1.0);

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        float rough = hairRoughness(sampleMap(roughness, i.texcoord16().xy).x);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(rough));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), npcHairEmissive(emMask) + glow) /
                             readExposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(alpha * saturate(abs(dot(viewDir, geomNormal)) * 10.0), i.position().xy);
        float hn = hairNoise(i.texcoord11().zw);
        h.strand = (hn + 0.219520003) * tangent.xyz + bitangent * (hn + 1.0);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
