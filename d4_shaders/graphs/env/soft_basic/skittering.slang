// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' soft skittering surface (`scene_def_gsoft_basic_skittering`): the soft surface
// with EnvLayered2Skittering's creatures crawling over its dyed albedo.

#include "prelude.slangh"
__include "graphs/env/layered/world_blend";

namespace diablo4::env
{
/// The creatures over a pixel: their colour, how much of it shows (the element's mask, the
/// atlas's alpha, the dye's mask), their glow and whether the run shows them now.
struct SoftSkitter
{
    float3 color;
    float mask, glow, on;
};

/// EnvLayered2Skittering's creatures on the set @p set (its rings, turn, distortion and run),
/// the dye's mask at @p dyeMaskUv; the atlas's UV scaled in this program's order.
SoftSkitter softSkitter(float2 set, float2 dyeMaskUv)
{
    float now = scene::time();
    float2 uv = mat(SkitteringScale) * set;
    float ring = ceil(sqrt(uv.x * uv.x + uv.y * uv.y));
    float2 flowUv = mat(SkitteringDistortionScale) * set + now * mat(SkitteringDistortionSpeed);
    float2 flow = ((sampleMap(skitterFlowMap, flowUv).xy - 0.5) * 2.0) * mat(SkitteringDistortionStrength);
    float angle = (ring * mat(SkitteringRotationScatter) + now * mat(SkitteringRotationSpeed)) * kDegreesToRadians;
    float sinA = sin(angle), cosA = cos(angle);
    float2 cell = (flow - 0.5) + float2(fmod(uv.x, 1.0), fmod(uv.y, 1.0));
    float2 at = float2(dot(cell, float2(cosA, -sinA)), dot(cell, float2(sinA, cosA))) + 0.5;
    float4 element = skitterElementMap.SampleBias(skitterSampler, at, scene::mipBias() - kSkitterElementMipBias);
    float mask = sampleMapWith(skitterMaskMap, skitterSampler, at).x;
    float size = sampleMapWith(skitterSizeMap, d4Sampler1, float2(ring * kSkitterSizeStep, 0.0)).x *
                     mat(SkitteringSizeVariation) + 1.0;
    float along = now * mat(SkitteringSpeed) + mat(SkitteringAlongPathTiling) * element.y;
    float2 atlasUv = float2(size * element.x, size * along) * mat(SkitteringElementSize);
    float atlasBias = scene::mipBias() - kSkitterAtlasMipBias;
    float4 creature = worldDye.SampleBias(skitterColorSampler, atlasUv, atlasBias);

    SoftSkitter s;
    s.color = creature.rgb;
    s.mask = (mask * creature.w) * sampleMap(worldDyeMask, dyeMaskUv).x;
    s.glow = (mat(EmissiveSkittering) * mask) * skitterColorMap.SampleBias(skitterColorSampler, atlasUv, atlasBias).x;
    s.on = max(float(sign(fmod(along, 1.0) - (1.0 - mat(SkitteringAmount)))), 0.0);
    return s;
}
} // namespace diablo4::env

/// The soft skittering's sets: the creatures' on TEXCOORD7.xy, the maps PropLayoutAt8's.
struct SoftSkitterUvs
{
    float2 creatures;
    env::Uvs maps;

    __init(Interpolants i)
    {
        creatures = i.texcoord7().xy;
        maps = PropLayoutAt8.uvs(i);
    }
};

/// The soft surface without an HSV shift or hit flash, the creatures over its dyed albedo before
/// the brightness, their glow (dithered) its only emission.
public struct EnvSoftSkittering : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        SoftSkitterUvs uv = SoftSkitterUvs(i);
        env::Uvs at = uv.maps;
        float4 base = sampleMap(albedo, at.albedo);
        Surface s = env::standardMaps(at, at.standard());
        env::SoftSkitter crawl = env::softSkitter(uv.creatures, at.dyeMask);
        float3 dyed = env::dyedAlbedo(base.rgb, at.dyeMask, i);
        s.albedo = env::softPlainAlbedo((crawl.mask * (crawl.color - dyed)) * crawl.on + dyed);

        float threshold = ditherThreshold(i.position().xy);
        float visible = ditherVisible(i, threshold);
        float alpha = saturate(mat(AlphaScalar) * base.a);
        s.emission = ditheredGlow(crawl.glow * crawl.on, threshold);
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }
};
