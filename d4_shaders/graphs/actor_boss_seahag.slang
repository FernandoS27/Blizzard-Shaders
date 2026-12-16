// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `boss_seahagDeathSkin_opaque_skin_dissolveWipe`: the sea hag's dead skin. A distorted
// noise (two scrolls of one map, times a mask) blends a second, noisy surface over the
// skin: its normals, colour, metal, roughness and emission. Its UVs are a UV set or a
// cylinder around the bounds along an axis of the material's choice. The skin glows
// toward a colour on its emissive mask and darkens away from a fresnel rim; frost
// spares the subsurface. A wipe map with a floor cuts the alpha.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the distortion map's transform (the translator's, as read).
#ifndef D4_MATTEX_SEAHAG_DISTORTION
#define D4_MATTEX_SEAHAG_DISTORTION 0
#endif

/// The angle around the bounds' axis and the height along it, with the axes turned so
/// that @p axis's (0 z, 1 x, 2 y) is the cylinder's.
float2 seahagCylinder(float4 obj, float axis, bool invert)
{
    float3 objTurned = axis == 1.0 ? obj.zxy : (axis == 2.0 ? obj.yzx : obj.xyz);
    float3 boundsMax = axis == 1.0 ? d4BoundsMax().zxy : (axis == 2.0 ? d4BoundsMax().yzx : d4BoundsMax().xyz);
    float3 boundsMin = axis == 1.0 ? d4BoundsMin().zxy : (axis == 2.0 ? d4BoundsMin().yzx : d4BoundsMin().xyz);
    float3 unitPos = ((invert ? -objTurned : objTurned) - boundsMin) / (boundsMax - boundsMin);
    return float2(d4AngleTurns(unitPos.y * 2.0 - 1.0, unitPos.x * 2.0 - 1.0), 1.0 - unitPos.z);
}

/// The translucency in TEXCOORD14's xy, the subsurface mask in 17's zw.
public struct SeahagLayout : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.translucency = i.texcoord14().xy;
        u.subsurface = i.texcoord17().zw;
        return u;
    }
};

public struct BossSeahagDeathSkin : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float2 uvLayer = i.texcoord15().xy;
        float vertexMask = i.texcoord11().z;

        // The noise layer's UVs: a UV set or the bounds' cylinder, pushed by the distortion.
        float type = mat(ChrNoiseUVType);
        float2 uvDistort = type == 0.0 ? uv0.xy
                         : type == 2.0 ? uv0.zw
                         : type == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uv0.xy;
        float2 distortXy = d4SampleWith(tex105, dissolveNoiseSampler,
                                        d4MatTexTransform(D4_MATTEX_SEAHAG_DISTORTION, uvDistort)).xy * 2.0 - 1.0;
        float2 cylinder = seahagCylinder(obj, mat(CylindricalUVProjectionDirection), mat(InvertCylindricalUVs) > 0.5);
        float2 uvOffset = float2(mat(UVDistortion1UStrength) * distortXy.x, mat(UVDistortion1VStrength) * distortXy.y) *
                          mat(UVDistortionGlobalStrength);
        float2 uvNoise = type == 0.0 ? i.texcoord16().xy
                       : type == 2.0 ? i.texcoord16().zw
                       : type == 1.0 ? cylinder : float2(0.0, 0.0);
        float noise = ((d4SampleWith(tex97, dissolveNoiseSampler, uvNoise + uvOffset).x * mat(NoiseMultiplyContrastFactor)) *
                       d4SampleWith(tex97, dissolveNoiseSampler, uvOffset + uvLayer).x) *
                      d4Sample(tex93, i.texcoord18().zw).x;

        // Normal: the layer's two normals blended, over the skin's map where the noise is.
        float2 layerXy = d4Sample(tex52, uvLayer).xy * 2.0 - 1.0;
        float layerZ = d4NormalZ(layerXy);
        float2 noiseXy = d4Sample(tex52, uvNoise).xy * 2.0 - 1.0;
        float noiseZ = d4NormalZ(noiseXy);
        float3 layerN = normalize(float3(noiseXy.x * layerZ + noiseZ * layerXy.x, noiseXy.y * layerZ + noiseZ * layerXy.y,
                                         noiseZ * layerZ));
        float2 skinXy = d4Sample(normal, i.texcoord13().zw).xy * 2.0 - 1.0;
        float skinZ = d4NormalZ(skinXy);
        float3 skinN = float3(skinXy, skinZ);
        float3 n = lerp(skinN, normalize(float3(skinXy.x * layerN.z + layerN.x * skinZ, skinXy.y * layerN.z + layerN.y * skinZ,
                                                skinZ * layerN.z)), noise);

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The rim: the fresnel off the skin's own normal, inverted where the material says.
        float rim = d4ActorFresnel(dot(v, normalize(mul(skinN, tbn))), mat(FresnelDoubleSided), mat(FresnelPower),
                                   mat(FresnelSlope));
        rim = d4InvertBy(rim, d4Switch(mat(FresnelInverse)));

        // Albedo: the skin away from the rim and its dark parts fades to its translucency
        // map's tint, glows toward the colour on the emissive mask, then the layer's noisy
        // colour where the noise is.
        float3 tint = d4Sample(tex104, i.texcoord14().xy).xyz;
        float lit = saturate(saturate(1.0 - d4LumaRec709(tint) * 60.0) + rim);
        float4 albedoMap = d4Sample(albedo, i.texcoord13().xy);
        float glowMask = mat(EmissiveMultiplier) * d4Sample(tex86, i.texcoord18().xy).x;
        float3 color = lerp(tint * 0.0500000007, albedoMap.xyz, lit);
        color = lerp(color, mat(ColorGlowColor).xyz, saturate(glowMask));
        float3 noiseColor = d4Sample(tex43, uvLayer).xyz * mat(ColorNoiseMultiplier) * d4Sample(tex45, uvNoise).xyz;
        color = lerp(color, noiseColor, noise);

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        color = hit.over(color);

        float metalness = lerp(d4Sample(metal, i.texcoord12().zw).x, mat(Metalness), noise);
        float wet = d4ActorWetness();
        color = color * d4WetDarkenMonster(metalness, wet);

        // Frost: an ice tint where the frozen state and the vertex mask allow, off the subsurface.
        float subsurface = d4Sample(tex145, i.texcoord17().zw).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = d4Pow(saturate((saturate(vertexMask) - 0.349999994) * 2.0), 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x * saturate(frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = (saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                saturate(d4Pow(d4BoundsAt(obj, 2) * 1.25, 10.0))) *
                       (1.0 - subsurface)) *
                      d4ActorSurfaceState().y;
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());

        float rough = d4Sample(roughness, i.texcoord19().xy).x;
        float roughLayer = (d4Sample(tex115, uvLayer).x + d4Sample(tex115, uvNoise).x) * 0.5;
        float skinEm = glowMask * (1.0 - rim);
        float layerEm = ((d4Sample(tex99, uvNoise).x - skinEm) + d4Sample(tex99, uvLayer).x) * noise;

        // The wipe: the map with the floor's map under it, kept where they reach 0.99.
        float wipe = d4SampleWith(tex12, dissolveSampler, i.texcoord15().zw).x + clamp(d4Sample(tex94, i.texcoord12().xy).x, 0.0, 0.99);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = lerp(rough, roughLayer, noise) * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = d4Sample(ao, i.texcoord17().xy).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), (hit.emission() + skinEm) + layerEm) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = (wipe >= 0.99 ? 1.0 : 0.0) * albedoMap.w;
        return s;
    }
};
