// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effects' water on actor meshes (V5 round 4, layer 18): the VFX graphs' recolour, glow
// and Helltide's water (nodes/vfx/actor.slang) over the scene behind, bent and dimmed as the
// flat water's is.

#include "prelude.slangh"
__include "graphs/vfx/actor";
__include "graphs/water/liquid";

namespace diablo4::water
{
/// How far the effects' water leans its normal per Normal Intensity.
static const float kVfxLean = 0.21952;
/// The world-space liquid counts the water behind it ten times over before its depth.
static const float kVfxThicknessScale = 10.0;
/// The CBMatTex transforms the world-space liquid's world sets take: the shape's, the colour's.
static const int kWorldLiquidShapeTransform = 3;
static const int kWorldLiquidColorTransform = 2;

/// vfxShape with the blood wave's dissolve: the vertex's value doubled by Alpha Dissolve, less
/// one, over the map raised to Alpha Dissolve Power Max, no harshness.
VfxShape bloodWaveShape<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset)
{
    float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) :
                                                               vfxPair(i, D4_VFX_PAIR_shape);
    shapeUv = D.move(shapeUv, offset, mat(UVDistortionShapeStrength));
    v.shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
    portableClip(v.shape - kShapeCutoff);

    v.dissolve = saturate(((VfxLayout.dissolveAmount(i) * 2.0) * mat(AlphaDissolve) - 1.0) +
                          saturate(powExp2(dissolveMap, mat(AlphaDissolvePowerMax))));
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    float under = 1.0 - mat(ColorGradientV) * values.z;
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
    return v;
}
} // namespace diablo4::water

/// Where `vfx_actor_unique_worldSpaceLiquid` reads its maps on the mesh.
public struct WaterWorldLiquidUvs
{
    public float2 distortion, normal1, normal2, shape, color, dissolve;

    public __init(Interpolants i)
    {
        distortion = i.texcoord12().xy;
        normal1 = i.texcoord8().zw;
        normal2 = i.texcoord8().xy;
        shape = i.texcoord9().zw;
        color = i.texcoord9().xy;
        dissolve = i.texcoord13().zw;
    }
};

/// `vfx_actor_gBufferWater_simulation_lit_pbr_water`: VfxActorSimulation's finish over the scene
/// behind (dimmed by Water Color Opacity), its glow's fresnel the vertex's x, its normal leaned
/// by Normal Intensity; dithered as VfxSimulationDithered, blended by that alpha.
public struct WaterVfxSimulation : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 color = water::refracted(water::leanedUv(i)) *
                       water::absorbed(mat(WaterColorOpacity) * kNegLog2E, mat(WaterTranslucency).xyz);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);
        float glow = vfxGlow(mat(Emissive) * actor::vfxValues().x, VfxSimulationLayout.fresnel(i).x);
        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glowExposed / viewExposure() : glowExposed;
        float lean = mat(NormalIntensity) * water::kVfxLean;

        Surface s;
        s.albedo = vfxWaterAlbedo(vfxHostileTint(recolored));
        s.roughness = vfxWaterRoughness(mat(Roughness));
        s.metal = mat(Metalness);
        s.ao = 1.0;
        s.normal = normalize(float3(lean, lean, 1.0));
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = VfxSimulationDithered.alpha(i);
        return s;
    }
};

/// `vfx_actor_unique_worldSpaceLiquid`: the scene behind, bent by the liquid's two normals and
/// dimmed by the water it sees through, tinted, the colour map over it where its mask says; cut
/// by the vertex's dissolve, blended by the soft edge and the vertex alpha.
public struct WaterWorldLiquid : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        WaterWorldLiquidUvs uv = WaterWorldLiquidUvs(i);
        float3 world = worldPosition(i);
        float2 worldUv = float2(mat(WorldSpaceTextureScale) * world.x, mat(WorldSpaceTextureScale) * world.y);
        float2 distort = toSigned(sampleMapWith(env::distortionMap, uvNoiseSampler, uv.distortion).xy);
        float2 push = water::liquidPush(distort, mat(UVDistortionShapeStrength));
        float2 shapeUv = (mat(Alpha1UVType) == TrailUvType.Trail ? uv.shape :
                          uvTransform(water::kWorldLiquidShapeTransform, worldUv)) + push;
        float2 colorUv = (mat(ColorUVType) == TrailUvType.Trail ? uv.color :
                          uvTransform(water::kWorldLiquidColorTransform, worldUv)) + push;

        // The scene behind, bent by the normals scaled by Distortion Multiplier.
        float3 n = normalize(water::liquidNormals(uv.normal1, uv.normal2));
        float bend = mat(DistortionMultiplier);
        float viewZ = i.viewPosition().z;
        float2 behindUv = water::refractedUv(water::screenUv(i), tangentToView(float3(bend * n.x, bend * n.y, n.z), i),
                                             viewZ);
        float depth = ((water::thickness(behindUv, viewZ) * water::kVfxThicknessScale) * mat(WaterDepthOverride)) *
                      kNegLog2E;
        float3 behind = water::refracted(behindUv) * water::absorbed(depth, mat(WaterTranslucency).xyz);
        float3 tinted = lerp(behind, mat(ColorGlobalTint).xyz, mat(ColorGlobalTint).w);
        float opacity = mat(WaterColorOpacity) * sampleMap(water::liquidFoamMap, shapeUv).x;
        float dissolve = toSigned(VfxLayout.dissolveAmount(i)) +
                         sampleMapWith(vfx::dissolveMap, uvNoiseSampler, uv.dissolve).x;

        Surface s;
        s.albedo = lerp(tinted, sampleMap(albedo, colorUv).rgb, opacity);
        s.roughness = mat(Roughness);
        s.metal = gbuffer::encodeMetalOver(mat(MultiMatMetallic00), mat(SpecularReflectance));
        s.ao = 1.0;
        s.normal = tangentToView(n, i);
        s.emission = mat(Emissive);
        s.coverage = 1.0;
        s.alpha = (env::softEdge(i) * i.color0().x) * (saturate(dissolve) < 0.5 ? 0.0 : 1.0);
        return s;
    }
};

/// `vfx_actor_unique_bloodWave`: VfxActorUberTested's alpha-tested uber (`_alphatest`'s fresnel
/// alpha, the material's roughness and metal) with its own dissolve (water::bloodWaveShape), its
/// colour laid over the scene behind as deep as Water Color Depth Scalar says, its alpha softened
/// against the scene and faded out by distance where the material says, its glow the mask alone;
/// the alpha written as its occlusion too, blended by it.
public struct WaterVfxBloodWave<N : IVfxNoise, D : IVfxDistortion> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float2 offset = D.offset<VfxActorSkinned>(i, values);
        VfxShape v = water::bloodWaveShape<N, D>(i, values, offset);
        float fresnelAlpha = VfxFormAlphaTest.fresnelAlpha(i.texcoord(D4_VFX_FRESNEL));
        float2 gradient = vfxGradientClamp(v.gradient);
        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 mapColor = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;

        // The colour over the scene behind, as much as the water there is deep.
        float viewZ = i.viewPosition().z;
        float2 behindUv = water::refractedUv(water::screenUv(i), tangentToView(i.viewNormal(), i), viewZ);
        float deep = saturate((water::thickness(behindUv, viewZ) * water::kVfxThicknessScale) *
                              mat(WaterColorDepthScalar));
        float3 through = mapColor * water::refracted(behindUv);
        float3 color = ((through - mapColor) + (mapColor - through) * deep) * mat(WaterColorBlend) + mapColor;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        // The shape's alpha, the vertex's, softened against the scene and faded out by distance;
        // then the druid's, the exposure's lerp from Low to High EV Alpha, and the test.
        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = unlit * fresnelAlpha;
        float alpha = matOn(UseVertexAlpha) ? shaped * i.color0().w : shaped;
        float gap = forward::depthGap(viewZ, i.position().xy);
        float soft = forward::softFade(gap, mat(AlphaSoftDistance));
        alpha = alpha * (matOn(InvertSoftAlpha) ? 1.0 - soft : soft);
        alpha = matOn(UseAlphaSoftFadeOutDistance) ? (1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance))) * alpha :
                                                     alpha;
        float exposure = viewExposure();
        float ev = exposureLevel(exposure);
        alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
        alpha = saturate((alpha * i.color1().x) * ((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)));
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        float glow = vfxEmissiveMask(i, values) * mat(EmissiveMultiplier);
        float emission = matOn(ExposureCompensationEnabled) ? glow / exposure : glow;

        // Helltide's water, as the tested uber takes it.
        float wet = vfxWet();
        bool helltide = matOn(RecolorForHelltideWater);
        float3 tinted = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        float3 n = unpackNormal(sampleMap(vfx::normalMap, normalUv).xy);
        n = float3(n.x * mat(NormalIntensity), n.y * mat(NormalIntensity), (n.z - 1.0) * mat(NormalIntensity) + 1.0);

        Surface s;
        s.albedo = helltide ? ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * wet + tinted : tinted;
        s.roughness = helltide ? wet * (vfx::kWaterRoughness - shaped) + shaped : mat(Roughness);
        s.metal = mat(MultiMatMetallic00);
        s.normal = rsqrt(dot(n, n)) * n;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
        s.ao = s.alpha;
        return s;
    }
};
