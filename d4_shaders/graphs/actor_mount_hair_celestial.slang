// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' celestial hair (`mount_hair_celestial`): the mount hair's strands with a
// night sky in them. A nebula, distorted on screen and parallaxed by the view, and stars
// brighten the strands and light them; a distorted noise and the nebula thin the
// coverage, which the exposure scales between two alphas.

implementing d4_shaders;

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
public struct MountHairCelestial : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        // The sky's UVs: the pixel on screen, the nebula's distorted and parallaxed by the
        // tangent-space view.
        float2 screen = (gStatic[47].xy * i.position().xy - gStatic[46].yw) / gStatic[46].xz;
        float2 distort = d4Sample(tex105, d4MatTexTransform(D4_MATTEX_HAIR_SKY_DISTORTION, screen)).xy;
        float2 nbRaw = d4Sample(normal, i.texcoord12().xy).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 crossed = cross(g, t.xyz);
        float3 bitangent = crossed * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vt = -p;
        float3 tv = float3(mad(t.z, vt.z, mad(t.y, vt.y, t.x * vt.x)),
                           mad(bitangent.z, vt.z, mad(bitangent.y, vt.y, (t.w * vt.x) * crossed.x)),
                           mad(g.z, vt.z, mad(g.y, vt.y, g.x * vt.x)));
        float r = rsqrt(dot(tv, tv));
        float kN = saturate(i.texcoord17().x) * mat(CelestialNebularBumpOffset);
        float2 uvNebula = d4MatTexTransform(D4_MATTEX_HAIR_NEBULA, mat(UVDistortionColorStrength) * distort + screen) +
                          float2(((kN * -1.5) * tv.x) * r, ((kN * 1.5) * tv.y) * r);
        float2 noiseD = d4SampleWith(tex105, uvNoiseSampler, i.texcoord14().zw).xy * 2.0 - 1.0;
        float2 uvNoise = d4MatTexTransform(D4_MATTEX_HAIR_NOISE, float2(mat(UVDistortion1UStrength) * noiseD.x,
                                                                        mat(UVDistortion1VStrength) * noiseD.y) +
                                                                     i.texcoord12().zw);

        float ao = d4Sample(ao, i.texcoord11().xy).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, heroSmooth01(saturate(grad * 2.0)));
        hair = lerp(hair, mat(HairTipColor).xyz, heroSmooth01(saturate((grad - 0.5) * 2.0)));
        float3 stars = d4Sample(tex201, i.texcoord14().xy).xyz * d4Sample(tex108, i.texcoord15().xy).x;
        float nebula = d4Sample(tex86, uvNebula).x;
        float noise = tex100.SampleGrad(d4Sampler0, uvNoise, d4DdxCoarse(uvNoise), float2(0.0, 0.0)).x *
                      mat(AlphaNoiseMultiplier);
        float4 albedoMap = d4Sample(albedo, uv0);

        // The strands brightened by the nebula and the stars, which light the emissive mask.
        float3 strands = albedoMap.xyz * hair;
        float emMask = (mat(CelestialStarEmissiveIntensity) * stars.x + nebula * mat(CelestialNebularEmissiveMultiplier)) +
                       d4Sample(tex86, i.texcoord13().xy).x;
        float3 color = lerp((strands * nebula + strands) + mat(CelestialStarColorIntensity) * stars,
                            hairEmissiveColor(i.texcoord15().zw), mat(HairEmissiveColorLerp) * emMask);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        // Held off by row 59's x, as the NPCs' hair.
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));

        // Coverage: the albedo's alpha toward 1 by its influence, times the noise and the
        // nebula less the noise under the mask; scaled between the alphas by the exposure.
        float coverage = mat(AlphaTextureInfluence) * (albedoMap.w * i.color0().x - 1.0) + 1.0;
        float sky = (noise + nebula) - d4Sample(tex87, i.texcoord13().zw).x * noise;
        float ev = saturate((min(max(d4Exposure(tex151, exposureSampler), 0.125), 2.0) - 0.125) * 0.533333361);
        float evAlpha = (mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha);
        float alpha = min(max((mat(AlphaMultipler) * saturate(coverage * sky)) * evAlpha, 0.00999999978), 1.0);

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        h.surface.roughness = lerp(hairRoughness(d4Sample(roughness, i.texcoord16().xy).x) * (1.0 - wet * 0.600000024),
                                   0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), npcHairEmissive(emMask) + glow) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(alpha * saturate(abs(dot(vd, g)) * 10.0), i.position().xy);
        float hn = hairNoise(i.texcoord11().zw);
        h.strand = (hn + 0.219520003) * t.xyz + bitangent * (hn + 1.0);
        h.shading = hairShading(hairReflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
