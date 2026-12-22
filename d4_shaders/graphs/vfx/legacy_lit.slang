// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The colour the old actors that bend the scene lay over it (their pass 1; pass 0 is
// graphs/screen/liquid_reflection.slang and legacy_masked.slang): the liquids
// `actor_postDist_liquidReflection`, its `_vertAnim` and its `_B` form, and
// `actor_postDistortion_color`. All but `_B` are of one colour, Color Global Tint, recoloured as
// the skinned uber's. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/screen/legacy_masked";
__include "graphs/screen/liquid_reflection";
__include "graphs/vfx/sphere_lit";

/// What the liquids of one colour differ in.
public interface IVfxLiquidBody
{
    /// The tangent-space normal their fresnel reads.
    static float3 fresnelNormal(Interpolants i);
    /// How solid the liquid is, by its unit @p fresnel.
    static float body(Interpolants i, float fresnel);
}

/// `actor_postDist_liquidReflection`: a normal map (pair 0) at normal 1 power, and a noise (1)
/// under a shape (7).
public struct VfxLiquidBodyMapped : IVfxLiquidBody
{
    public static float3 fresnelNormal(Interpolants i)
    {
        float3 n = unpackNormal(sampleMap(vfx::normalMap, VfxLiquidLayout.pair(i, 0)).xy);
        return float3(mat(Normal1Power) * n.x, mat(Normal1Power) * n.y, n.z);
    }
    public static float body(Interpolants i, float fresnel)
    {
        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, VfxLiquidLayout.pair(i, 7)).x;
        float noise = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, VfxLiquidLayout.pair(i, 1)).x;
        return ((shape * mat(AlphaShapeNoiseMultiplier)) * noise) * fresnel;
    }
};

/// `_vertAnim`: no normal map (the program keeps the lean its graph leaves in its place), and a
/// noise (pair 0) that Noise 1 - Alpha lerp to white adds to.
public struct VfxLiquidBodyNoise : IVfxLiquidBody
{
    public static float3 fresnelNormal(Interpolants i) { return float3(0.5, 0.5, 1.0); }
    public static float body(Interpolants i, float fresnel)
    {
        return mat(Noise1AlphaLerpToWhite) + sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, VfxLiquidLayout.pair(i, 0)).x * fresnel;
    }
};

/// A liquid of one colour: as solid as its rim (turned about by Fresnel Inverse) by @p B, glowing
/// by the actor's emissive scale; a fully rough dielectric on the mesh's own normal.
public struct VfxLiquidLit<B : IVfxLiquidBody> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        // The game normalizes the unit view direction once more.
        float facing = dot(normalize(normalize(-i.viewPosition())), normalize(tangentToView(B.fresnelNormal(i), i)));
        float fresnel = actor::fresnel(facing, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        float body = B.body(i, saturate(invertBy(fresnel, asSwitch(mat(FresnelInverse)))));
        float exposure = viewExposure();
        float3 recolored = vfxTintedRecolor(i, mat(ColorGlobalTint).xyz);
        return float4(vfxRoughLitColor(i, recolored, body, VfxActorSkinned.values(i).x, exposure, normalize(i.viewNormal()),
                                       vfxNoiseSampler),
                      vfxRoughLitAlpha(i, body, exposure));
    }
};

/// What a liquid's roughness @p roughness becomes in Helltide's water: toward its own, smoother
/// the less solid (@p body) the surface is.
float vfxWetRoughness(float roughness, float body)
{
    return saturate(matOn(RecolorForHelltideWater) ? vfxWet() * (vfx::kWaterRoughness - body) + body : roughness);
}

namespace diablo4::legacy
{
/// The mapped normal's -1 folded into the flat normal it leans from.
static const float kUnmappedNormalLow = -1.0 - kUnmappedNormal; // formula
} // namespace diablo4::legacy

/// `actor_postDist_liquidReflection_B`: a mapped colour (pair 7) and a fake reflection, a noise
/// read where the view reflects off the normal map (0) leant by fake reflection normal strength,
/// which takes the colour toward Reflection Color Tint, the light through it toward its own
/// colour, and adds to the shape (8, by noise 2).
public struct VfxLiquidReflecting : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 texel = sampleMap(vfx::normalMap, VfxLiquidLayout.pair(i, 0)).xy;
        float3 n = unpackNormal(texel);
        float strength = mat(FakeReflectionNormalStrength);
        float3 leant = float3((texel * 2.0 + legacy::kUnmappedNormalLow) * strength + legacy::kUnmappedNormal,
                              (n.z - 1.0) * strength + 1.0);
        float3 P = i.viewPosition();
        float3 toEye = normalize(-P);
        float2 reflected = (toEye.xy + VfxLiquidLayout.pair(i, 1)) - (dot(toEye, leant) * 2.0) * leant.xy;
        float reflection = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, reflected).x * mat(FakeReflectionStrength);

        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, VfxLiquidLayout.pair(i, 8)).x;
        float body = saturate((shape * (reflection + mat(AlphaMultipler))) * sampleMap(vfx::noiseMap2, VfxLiquidLayout.pair(i, 2)).x);
        float3 base = sampleMap(vfx::colorMap, VfxLiquidLayout.pair(i, 7)).xyz * mat(ColorGlobalTint).xyz;
        float3 color = saturate(saturate((mat(ReflectionColorTint).xyz - base) * reflection + base) * mat(ColorIntensity));
        float3 through = mat(ParticleTranslucencyColor).xyz * mat(ParticleTranslucencyColor).w;
        float3 mirrored = mat(FakeReflectionTranslucencyColor).xyz * mat(FakeReflectionTranslucencyColor).w;
        float3 translucency = saturate(((mirrored - through) * reflection + through) * color);

        // Normal Intensity scales the tilt twice.
        float tilt = mat(NormalIntensity) * mat(NormalIntensity);
        float3 N = normalize(tangentToView(normalize(float3(tilt * n.x, tilt * n.y, tilt * (n.z - 1.0) + 1.0)), i));
        float exposure = viewExposure();
        float3 albedo = saturate(color);
        float metalness = saturate(mat(Metalness));
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, metalness, vfxWetRoughness(mat(Roughness), body));
        // Specular Reflectance 1: four times pixellight's dielectric.
        float3 metalTint = metalness * (albedo - actorlight::kReflectanceF0);
        px.f0 = metalTint + actorlight::kReflectanceF0;
        px.f0Rest = (1.0 - actorlight::kReflectanceF0) - metalTint;
        float emission = vfxExposedGlow(VfxActorSkinned.values(i).x, exposure);
        float3 lit = pixellight::shadeSoftTranslucent(px, albedo * emission, translucency, vfxNoiseSampler);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      vfxRoughLitAlpha(i, body, exposure));
    }
};

/// What `actor_postDistortion_color`'s colour pass reads its maps at: pairs two to a TEXCOORD from
/// 7, noise 1, noise 2, the shape and the dissolve; the actor's dissolve in TEXCOORD3.
public struct VfxPostDistortionColorUvs
{
    [ForceInline] public static float2 noise1(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 noise2(Interpolants i) { return i.texcoord7().zw; }
    [ForceInline] public static float2 shape(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float2 dissolve(Interpolants i) { return i.texcoord8().zw; }
};

/// `actor_postDistortion_color`: Color Global Tint, as solid as the shape by the two noises, cut
/// by the dissolve as its pass 0 cuts it; lit on the mesh's own normal, with no glow.
public struct VfxPostDistortionColor : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float gap = forward::depthGap(P.z, i.position().xy);
        float amount = (mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * VfxLegacyPostDistortion.dissolveKept(gap);
        float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, VfxPostDistortionColorUvs.dissolve(i)).x;
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, VfxPostDistortionColorUvs.noise2(i)).x;
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, VfxPostDistortionColorUvs.noise1(i)).x;
        noise2 = matOn(Noise2Inverse) ? 1.0 - noise2 : noise2;
        noise1 = matOn(Noise1Inverse) ? 1.0 - noise1 : noise1;
        float noise = saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1);
        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, VfxPostDistortionColorUvs.shape(i)).x;
        float body = (((mat(AlphaShapeNoiseMultiplier) * mat(ColorGlobalTint).w) * shape) * noise) *
                     vfx::uberDissolve(amount, dissolve);

        float3 albedo = saturate(vfxWetTinted(vfxTintedRecolor(i, mat(ColorGlobalTint).xyz), body));
        pixellight::Pixel px = pixellight::pixel(P, normalize(i.viewNormal()), normalize(-P), albedo, saturate(mat(Metalness)),
                                                 vfxWetRoughness(mat(Roughness), body));
        float3 lit = pixellight::shade(px, float3(0.0, 0.0, 0.0), vfxNoiseSampler);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      body);
    }
};
