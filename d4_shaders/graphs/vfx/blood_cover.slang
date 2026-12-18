// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The blood cover (`vfx_actor_unique_bloodCover`, layer 22): a colour map recoloured as the
// uber's, cut by a dissolve two noises and a shape map break, softened against the scene, over
// a normal map leant toward the vertex's. Its root is roots/blend/water_blend_ps.slang (the
// normal in view space, the alpha in every w lane).

#include "prelude.slangh"

namespace diablo4::bloodcover
{
/// The UV distortion's map (`10`).
public property Texture2D<float4> distortionMap { get { return tex10; } }
/// The alpha's shape map (`103`) [inferred].
public property Texture2D<float4> shapeMap { get { return tex103; } }

/// Noise 1 over the dissolve map: lifted by a half, then scaled back under 1.
public static const float kNoiseScale = 0.6666667;  // formula: 1 / 1.5
/// The power of the dissolve map by which noise 2 takes the cut over, and its gain.
public static const float kTakeoverPower = 3.0;
public static const float kTakeoverGain = 10.0;
/// Noise 2's level where its cut turns from removing to keeping.
public static const float kNoise2Edge = 0.35;
/// How far the mapped normal leans from the vertex's.
public static const float kNormalLean = 0.15;
} // namespace diablo4::bloodcover

/// The six UV sets the vertex packs from TEXCOORD7.
struct VfxBloodCoverUvs
{
    float2 dissolve, shape, noise1, distortion, noise2, color;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord7(), dissolve, shape);
        split(i.texcoord8(), noise1, distortion);
        split(i.texcoord9(), noise2, color);
    }
};

/// The colour map (by the vertex colour where Use Vertex Color) hue-shifted, graded, remapped
/// and hostile-tinted as the uber's; the alpha the dissolve's cut, by noise 1 over the dissolve
/// map, noise 2 taking over where the map is strong, plus the shape; the soft edges against the
/// scene, the druid's, the vertex's and the exposure's alpha and the threshold; Helltide's water
/// by the cut; the normal map at the colour's UV leant toward the vertex's normal.
public struct VfxBloodCover : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VfxBloodCoverUvs uv = VfxBloodCoverUvs(i);
        float2 warp = sampleMap(bloodcover::distortionMap, uv.distortion).xy;
        float2 colorUv = warp * mat(UVDistortionNormal2Strength) + uv.color;

        // The colour.
        float3 color = sampleMap(albedo, colorUv).xyz * mat(ColorIntensity);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 hsv = rgbToHsv(color * mat(ColorGlobalTint).xyz);
        float3 graded = vfx::grade(hsvToRgb(float3(frac(hsv.x + mat(HSVHueShift)), hsv.y, hsv.z)));
        float3 tinted = vfxHostileTint(vfx::damageRemap(graded));

        // The cut.
        float noise1 = sampleMap(vfx::noiseMap1, warp * mat(UVDistortionNoiseStrength) + uv.noise1).x;
        float dissolveMap = sampleMap(vfx::dissolveMap, uv.dissolve).x;
        float d = ((noise1 + 0.5) * bloodcover::kNoiseScale) * dissolveMap - mat(AlphaDissolve);
        float noise2 = sampleMap(vfx::noiseMap2, warp * mat(UVDistortionNoise2Strength) + uv.noise2).x;
        float shape = sampleMap(bloodcover::shapeMap, warp * mat(UVDistortionShapeStrength) + uv.shape).x;
        float takeover = saturate(powExp2(dissolveMap, bloodcover::kTakeoverPower) * bloodcover::kTakeoverGain);
        float edge = saturate(noise2 * 2.0) * sign(noise2 - bloodcover::kNoise2Edge);
        float cut = saturate((takeover * (edge - 1.0) + 1.0) * ((saturate(sign(d)) - 1.0) + shape));

        // The alpha.
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float soft = forward::softFade(gap, mat(AlphaSoftDistance));
        float alpha = matOn(UseVertexAlpha) ? cut * i.color0().w : cut;
        alpha = alpha * (matOn(InvertSoftAlpha) ? 1.0 - soft : soft);
        alpha = matOn(UseAlphaSoftFadeOutDistance) ? (1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance))) * alpha :
                                                     alpha;
        alpha = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) * alpha);
        alpha = forward::thresholded(saturate((alpha * i.color1().x) * forward::exposureAlpha(viewExposure())));

        // The normal: the map's leant toward the vertex's (the map's own space against view
        // space, as the game's graph adds them), then its intensity.
        float3 n = unpackNormal(sampleMap(normal, colorUv).xy);
        float3 vertexN = tangentToView(n, i);
        float2 leantXy = (n.xy - vertexN.xy) * bloodcover::kNormalLean + vertexN.xy;
        float leantZLess1 = (vertexN.z - 1.0) + (n.z - vertexN.z) * bloodcover::kNormalLean;
        float3 m = float3(mat(NormalIntensity) * leantXy.x, mat(NormalIntensity) * leantXy.y,
                          mat(NormalIntensity) * leantZLess1 + 1.0);

        float wet = vfxWet();
        bool water = matOn(RecolorForHelltideWater);
        float3 sea = scene::helltideWaterColor();
        Surface s;
        s.albedo = water ? ((sea - tinted) + (sea * vfx::kWaterDarken) * cut) * wet + tinted : tinted;
        s.roughness = water ? wet * (vfx::kWaterRoughness - cut) + cut : mat(Roughness);
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = 1.0;
        s.normal = rsqrt(dot(m, m)) * m;
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
        return s;
    }
};
