// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Neyrelle's cinematic programs (`IGC_NBB_1130_FX_neyrelle_*`): the IGC surface
// lerped from a second set by IGC Color Lerp, and a glow of two noises scrolled
// round the bounds' cylinder, masked and edged by maps of its own, that also
// tints the albedo.

#include "prelude.slangh"
__include "graphs/env/igc/igc";

/// How sharp the sharp noise is, the share of IGC_Emissive_Min the mask lerps to, and
/// the red in the glow's colour (0.001687, 0, 1).
static const float kSharpNoisePower = 10.0;
static const float kEmissiveMinShare = 0.25;
static const float kGlowRed = 0.001687;

/// The two noises' UV: the angle round the bounds' z axis and the height down it
/// (TEXCOORD7 the object position), both scrolled and scaled by IGC_UV_ScaleX.
float2 neyrelleNoiseUv(float3 obj)
{
    float3 inBounds = boundsUvw(obj);
    float angle = angleTurns(toSigned(inBounds.y), toSigned(inBounds.x));
    return float2((angle + mat(Noise2UScrollSpeed) * scene::time()) * mat(IGCUVScaleX),
                  mat(IGCUVScaleX) * ((scene::time() * mat(Noise2VScrollSpeed) + 1.0) - inBounds.z));
}

/// The glow: a mask lerps IGCEmissiveMultiplier towards a quarter of IGC_Emissive_Min
/// by the noises, the sharp noise lifts it, an edge map shapes it, and
/// EmissiveMultiplier scales it.
float neyrelleGlow(float3 obj, float2 maskUv, float2 edgeUv)
{
    float2 uv = neyrelleNoiseUv(obj);
    float sharp = pow(sampleMap(env::neyrelleSharpNoiseMap, uv).x, kSharpNoisePower);
    float noise = sharp + sampleMap(env::neyrelleNoiseMap, uv).x * 2.0;
    float mask = sampleMap(env::neyrelleGlowMaskMap, maskUv).x;
    float glow = (mask * (mat(IGCEmissiveMin) * kEmissiveMinShare - mat(IGCEmissiveMultiplier))) * noise +
                 mat(IGCEmissiveMultiplier) * mask;
    return (mad(sharp, glow, glow) * pow(sampleMap(env::neyrelleEdgeMap, edgeUv).x, mat(IGCSCAEdgeEmissive))) *
           mat(EmissiveMultiplier);
}

/// The glow added to the lerped albedo, through a colour of (0.001687, 0, 1).
float3 neyrelleTinted(float3 second, float3 first, float colorLerp, float glow)
{
    return float3(mad(kGlowRed, glow, (first.x - second.x) * colorLerp + second.x),
                  (first.y - second.y) * colorLerp + second.y,
                  (second.z + glow) + (first.z - second.z) * colorLerp);
}

/// `IGC_NBB_1130_FX_neyrelle_IGC_opaque_subsurface_pbr`.
public struct EnvIgcNeyrelleSubsurface : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float colorLerp = mat(IGCColorLerp);
        IgcUvs uv = IgcUvs.neyrelleSubsurface(i);
        float4 base = sampleMap(albedo, uv.albedo);
        float glow = neyrelleGlow(uv.objectPos, uv.glowMask, uv.edge);
        float3 second = unpackNormal(sampleMap(env::neyrelleNormalMap, uv.secondNormal).xy);

        Surface s;
        s.albedo = neyrelleTinted(sampleMap(env::neyrelleAlbedoMap, uv.secondAlbedo).rgb, base.rgb, colorLerp, glow);
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = lerp(second, env::igcNormal(uv.normal), colorLerp);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        IgcUvs uv = IgcUvs.neyrelleSubsurface(i);
        float strength = saturate(max(sampleMap(env::thicknessMap, uv.thickness).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = sampleMap(subsurfaceMaskMap, uv.translucencyMask).x > 0.5;
        return env::thinTranslucency(on, sampleMap(env::translucencyColorMap, uv.translucency).rgb * strength);
    }
};

/// `IGC_NBB_1130_FX_neyrelle_igc_character_gbuff_lit_pbr`: the two-sided IGC
/// character's three detail maps (EnvIgcCharacter2Sided's blend order) on sets of
/// its own, its normal and colour lerped from a second set, tinted, and the glow.
public struct EnvIgcNeyrelleCharacter : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = IgcUvs.neyrelleCharacter(i);
        float colorLerp = mat(IGCColorLerp);
        float3 mask = sampleMap(dyeMaskMap, uv.detailMask).rgb;
        float rough1 = toSigned(sampleMap(detailRoughnessMap1, uv.detail1).x) * mat(RoughnessIntensityDetailMap1) +
                       mat(RoughnessOffsetDetailMap1);
        float rough2 = toSigned(sampleMap(detailRoughnessMap2, uv.detail2).x) * mat(RoughnessIntensityDetailMap2) +
                       mat(RoughnessOffsetDetailMap2);
        float rough3 = toSigned(sampleMap(detailRoughnessMap3, uv.detail3).x) * mat(RoughnessIntensityDetailMap3) +
                       mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + sampleMap(roughness, uv.roughness).x);

        float3 n = unpackNormal(sampleMap(normal, uv.normal).xy);
        float3 detail1 = unpackNormal(sampleMap(detailNormalMap1, uv.detail1).xy);
        float3 detail2 = unpackNormal(sampleMap(detailNormalMap2, uv.detail2).xy);
        float3 detail3 = unpackNormal(sampleMap(detailNormalMap3, uv.detail3).xy);
        float3 nLaid = DetailNormal(n, DetailLayer(detail1.xy, mask.r, mat(NormalIntensityDetailMap1)))
                           .over(DetailLayer(detail2.xy, mask.g, mat(NormalIntensityDetailMap2)))
                           .overStepwise(DetailLayer(detail3.xy, mask.b, mat(NormalIntensityDetailMap3)))
                           .unit();
        float3 detailed = env::igcTilt(nLaid, mat(IGCOverallNormalIntensity));
        float3 second = unpackNormal(sampleMap(env::neyrelleNormalMap, uv.secondNormal).xy);

        float glow = neyrelleGlow(uv.objectPos, uv.glowMask, uv.edge);
        float3 color = mat(IGCColorTint).xyz * lerp(sampleMap(env::neyrelleAlbedoMap, uv.secondAlbedo).rgb,
                                                    sampleMap(albedo, uv.albedo).rgb, colorLerp);

        actor::Surface s;
        s.albedo = float3(mad(kGlowRed, glow, color.x), color.y, color.z + glow);
        s.roughness = env::igcContrast(rough);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.viewNormal = tangentToView(lerp(second, detailed, colorLerp), i);
        s.emission = glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// Its translucency: the colour map at a strength from the thickness map.
public struct IgcNeyrelleCharacterTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcUvs uv = IgcUvs.neyrelleCharacter(i);
        float strength = saturate(max(sampleMap(env::thicknessMap, uv.thickness).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(env::translucencyColorMap, uv.translucency).rgb * strength;
    }
    public override static bool on(Interpolants i)
    {
        return sampleMap(subsurfaceMaskMap, IgcUvs.neyrelleCharacter(i).translucencyMask).x > 0.5;
    }
};
