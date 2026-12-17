// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_parallaxocclusion_vertAnim_vat_rigid_body_dynamic`: the
// parallax-occluded world-dyed surface (EnvParallaxOcclusion) on the VAT
// props' UV sets, its height flippable by EnvInvert, its steps uncapped and
// without the HSV shift.

#include "prelude.slangh"
__include "graphs/env/scene/variants";

namespace diablo4::env
{
/// The height at @p uv as EnvInvert flips it, in the game's order.
float pomHeightInverted(float2 uv, float2 dx, float2 dy)
{
    float height = pomHeight(uv, dx, dy);
    return invertBy(height, mat(EnvInvert));
}

/// The parallax's steps as pomSteps counts them, without the cap of 10.
int pomStepsUncapped(float cosine)
{
    float most = clamp(mat(EnvPomMaxSamples), 1.0, kPomMostSteps);
    float least = clamp(mat(EnvPomMinSamples), 1.0, kPomMostSteps);
    return min(max(int(floor(cosine * (least - most) + most)), 1), 32);
}
} // namespace diablo4::env

/// The VAT's sets push the parallax's up to TEXCOORD10-13: metal and the occlusion's
/// own, the albedo and its second set, its third set and the normal, the dye's mask
/// and the roughness.
struct PomVatLayout
{
    static env::OwnUvs uvs(Interpolants i)
    {
        env::OwnUvs u;
        split(i.texcoord10(), u.metal, u.ao);
        split(i.texcoord11(), u.maps.albedo, u.maps.aoSecond);
        split(i.texcoord12(), u.maps.aoThird, u.normal);
        split(i.texcoord13(), u.maps.dyeMask, u.roughness);
        return u;
    }
};

public struct EnvParallaxOcclusionVat : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs at = PomVatLayout.uvs(i);
        float2 uv0 = at.maps.albedo, dx = ddxCoarse(uv0), dy = ddyCoarse(uv0);
        float height = mat(EnvPomHeight);

        float3 geomNormal = i.viewNormal(), tanView = tangentView(-i.viewPosition(), i);
        float3 ray = float3(tanView.x, -tanView.y, tanView.z);
        float invLen = rsqrt(dot(ray, ray));
        float rayZ = ray.z * invLen;
        float2 offset = ray.xy * height * invLen * (sqrt(1.0 - rayZ * rayZ) / rayZ);

        int steps = env::pomStepsUncapped(abs(geomNormal.z));
        float stepHeight = 1.0 / float(steps);
        float2 step = stepHeight * offset;
        float2 uv = uv0;
        float layer = 1.0, previous = 1.0, sampled = 1.0;
        for (int k = 0; k < steps; k++)
        {
            uv -= step;
            sampled = env::pomHeightInverted(uv, dx, dy);
            layer -= stepHeight;
            if (sampled > layer)
                break;
            previous = sampled;
        }
        float above = layer + stepHeight;
        float after = layer - sampled, before = above - previous;
        float hit = (before * layer - after * above) / ((before + env::kPomEpsilon) - after);
        float2 shifted = uv0 - (1.0 - hit) * offset;

        float3 light = viewToTangent(mul((float3x3)scene::view(), float3(0.5, 0.5, 0.5)), i);
        float shadow;
        if (light.z < 0.0)
            shadow = 0.0;
        else
        {
            float3 toLight = float3(light.x, -light.y, light.z);
            float lightInvLen = rsqrt(dot(toLight, toLight));
            float lightZ = light.z * lightInvLen;
            int lightSteps = env::pomStepsUncapped(abs(lightZ));
            float lightStep = 1.0 / float(lightSteps);
            float2 march = toLight.xy * height * lightInvLen * (sqrt(1.0 - lightZ * lightZ) / lightZ) * lightStep;
            float penumbra = mat(EnvPomShadowPenumbra) * env::kPenumbraScale;
            float hitHeight = env::pomHeight(shifted, dx, dy);
            float level = (hitHeight + env::kPomEpsilon) + (hitHeight * -2.0 + 1.0) * mat(EnvInvert);
            float2 at = shifted;
            shadow = 1.0;
            for (int j = 0; j < lightSteps; j++)
            {
                at += march;
                float marchedHeight = env::pomHeightInverted(at, dx, dy);
                level += lightStep;
                if (level < marchedHeight)
                {
                    float depth = (1.0 - float(j) / float(lightSteps)) * (marchedHeight - level);
                    shadow = min(shadow, penumbra * ((1.0 - depth) / depth));
                }
            }
        }
        shadow = saturate((1.0 - mat(EnvPomShadowOpacity)) + shadow);

        bool standard = mat(StandardTextureUVType) == UvSet.First;
        float3 base = sampleMap(albedo, shifted).rgb;

        Surface s;
        s.albedo = env::dyedAlbedo(base, at.maps.dyeMask, i) * shadow;
        s.roughness = sampleMap(roughness, standard ? shifted : at.roughness).x;
        s.metal = sampleMap(metal, standard ? shifted : at.metal).x;
        s.ao = sampleMap(ao, at.maps.occlusion(standard ? shifted : at.ao)).x;
        s.normal = unpackNormal(sampleMap(normal, standard ? shifted : at.normal).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
