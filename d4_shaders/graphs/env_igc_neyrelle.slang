// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Neyrelle's cinematic programs (`IGC_NBB_1130_FX_neyrelle_*`): the IGC surface
// lerped from a second set by IGC Color Lerp, and a glow of two noises scrolled
// round the bounds' cylinder, masked and edged by maps of its own, that also
// tints the albedo.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The two noises' UV: the angle round the bounds' z axis and the height down it
/// (TEXCOORD7 the object position), both scrolled and scaled by IGC_UV_ScaleX.
float2 neyrelleNoiseUv(float3 obj)
{
    float3 inBounds = (obj - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
    float angle = angleTurns(inBounds.y * 2.0 - 1.0, inBounds.x * 2.0 - 1.0);
    return float2((angle + mat(Noise2UScrollSpeed) * scene::time()) * mat(IGCUVScaleX),
                  mat(IGCUVScaleX) * ((scene::time() * mat(Noise2VScrollSpeed) + 1.0) - inBounds.z));
}

/// The glow: a mask (202) lerps IGCEmissiveMultiplier towards a quarter of
/// IGC_Emissive_Min by the noises, the sharp noise lifts it, an edge map (42)
/// shapes it, and EmissiveMultiplier scales it.
float neyrelleGlow(float3 obj, float2 maskUv, float2 edgeUv)
{
    float2 uv = neyrelleNoiseUv(obj);
    float sharp = pow(sampleMap(tex99, uv).x, 10.0);
    float noise = sharp + sampleMap(tex98, uv).x * 2.0;
    float mask = sampleMap(tex202, maskUv).x;
    float glow = (mask * (mat(IGCEmissiveMin) * 0.25 - mat(IGCEmissiveMultiplier))) * noise + mat(IGCEmissiveMultiplier) * mask;
    return (mad(sharp, glow, glow) * pow(sampleMap(tex42, edgeUv).x, mat(IGCSCAEdgeEmissive))) * mat(EmissiveMultiplier);
}

/// The glow added to the lerped albedo, through a colour of (0.001687, 0, 1).
float3 neyrelleTinted(float3 second, float3 first, float colorLerp, float glow)
{
    return float3(mad(0.00168700004, glow, (first.x - second.x) * colorLerp + second.x),
                  (first.y - second.y) * colorLerp + second.y,
                  (second.z + glow) + (first.z - second.z) * colorLerp);
}

/// `IGC_NBB_1130_FX_neyrelle_IGC_opaque_subsurface_pbr`.
public struct EnvIgcNeyrelleSubsurface : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float colorLerp = mat(IGCColorLerp);
        float4 base = sampleMap(albedo, i.texcoord10().xy);
        float glow = neyrelleGlow(i.texcoord7().xyz, i.texcoord13().xy, i.texcoord12().zw);
        float3 second = unpackNormal(sampleMap(tex51, i.texcoord11().xy).xy);

        Surface s;
        s.albedo = neyrelleTinted(sampleMap(tex43, i.texcoord13().zw).rgb, base.rgb, colorLerp, glow);
        s.roughness = env::igcRoughness(i.texcoord8().xy);
        s.metal = sampleMap(metal, i.texcoord9().xy).x;
        s.ao = sampleMap(ao, i.texcoord10().zw).x;
        s.normal = lerp(second, env::igcNormal(i.texcoord11().zw), colorLerp);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        float strength = saturate(max(sampleMap(tex104, i.texcoord12().xy).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        bool on = sampleMap(tex145, i.texcoord9().zw).x > 0.5;
        return env::thinTranslucency(on, sampleMap(tex11, i.texcoord14().xy).rgb * strength);
    }
};

/// `IGC_NBB_1130_FX_neyrelle_igc_character_gbuff_lit_pbr`: the two-sided IGC
/// character's three detail maps (EnvIgcCharacter2Sided's blend order) on sets of
/// its own, its normal and colour lerped from a second set, tinted, and the glow.
public struct EnvIgcNeyrelleCharacter : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 uv11 = i.texcoord11(), uv12 = i.texcoord12(), uv13 = i.texcoord13(), uv15 = i.texcoord15();
        float colorLerp = mat(IGCColorLerp);
        float3 mask = sampleMap(tex54, uv13.xy).rgb;
        float rough1 = (sampleMap(tex218, uv12.xy).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap1) +
                       mat(RoughnessOffsetDetailMap1);
        float rough2 = (sampleMap(tex219, uv12.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap2) +
                       mat(RoughnessOffsetDetailMap2);
        float rough3 = (sampleMap(tex220, uv13.zw).x * 2.0 - 1.0) * mat(RoughnessIntensityDetailMap3) +
                       mat(RoughnessOffsetDetailMap3);
        float rough = saturate(((mask.r * rough1 + mask.g * rough2) + mask.b * rough3) + sampleMap(roughness, i.texcoord8().xy).x);

        float3 n = unpackNormal(sampleMap(normal, uv11.xy).xy);
        float3 detail1 = unpackNormal(sampleMap(tex212, uv12.xy).xy);
        float3 detail2 = unpackNormal(sampleMap(tex213, uv12.zw).xy);
        float3 detail3 = unpackNormal(sampleMap(tex214, uv13.zw).xy);
        float3 nLaid = DetailNormal(n, DetailLayer(detail1.xy, mask.r, mat(NormalIntensityDetailMap1)))
                           .over(DetailLayer(detail2.xy, mask.g, mat(NormalIntensityDetailMap2)))
                           .overStepwise(DetailLayer(detail3.xy, mask.b, mat(NormalIntensityDetailMap3)))
                           .unit();
        float3 detailed = env::igcTilt(nLaid, mat(IGCOverallNormalIntensity));
        float3 second = unpackNormal(sampleMap(tex51, uv11.zw).xy);

        float glow = neyrelleGlow(i.texcoord7().xyz, uv15.xy, i.texcoord14().zw);
        float3 color = mat(IGCColorTint).xyz * lerp(sampleMap(tex43, uv15.zw).rgb, sampleMap(albedo, i.texcoord9().zw).rgb,
                                                    colorLerp);

        actor::Surface s;
        s.albedo = float3(mad(0.00168700004, glow, color.x), color.y, color.z + glow);
        s.roughness = env::igcContrast(rough);
        s.metal = sampleMap(metal, i.texcoord9().xy).x;
        s.ao = sampleMap(ao, i.texcoord10().zw).x;
        s.viewNormal = tangentToView(lerp(second, detailed, colorLerp), i);
        s.emission = glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};

/// Its translucency: the colour map (tex11) at a strength from the thickness map.
public struct IgcNeyrelleCharacterTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float strength = saturate(max(sampleMap(tex104, i.texcoord14().xy).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, i.texcoord16().xy).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord10().xy).x > 0.5; }
};
