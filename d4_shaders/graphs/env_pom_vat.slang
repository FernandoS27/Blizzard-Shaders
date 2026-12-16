// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_parallaxocclusion_vertAnim_vat_rigid_body_dynamic`: the
// parallax-occluded world-dyed surface (EnvParallaxOcclusion) on the VAT
// props' UV sets, its height flippable by EnvInvert, its steps uncapped and
// without the HSV shift.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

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
    float most = clamp(mat(EnvPomMaxSamples), 1.0, 32.0);
    float least = clamp(mat(EnvPomMinSamples), 1.0, 32.0);
    return min(max(int(floor(cosine * (least - most) + most)), 1), 32);
}
} // namespace diablo4::env

public struct EnvParallaxOcclusionVat : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv0 = i.texcoord11().xy, dx = ddxCoarse(uv0), dy = ddyCoarse(uv0);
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
        float hit = (before * layer - after * above) / ((before + 0.00100000005) - after);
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
            float penumbra = mat(EnvPomShadowPenumbra) * 0.00999999978;
            float hitHeight = env::pomHeight(shifted, dx, dy);
            float level = (hitHeight + 0.00100000005) + (hitHeight * -2.0 + 1.0) * mat(EnvInvert);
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
        float3 dyed = env::worldDyed(base, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord13().xy);

        Surface s;
        s.albedo = (mat(EnvWorldDyeActive) > 0.5 ? dyed : base) * shadow;
        s.roughness = sampleMap(roughness, standard ? shifted : i.texcoord13().zw).x;
        s.metal = sampleMap(metal, standard ? shifted : i.texcoord10().xy).x;
        s.ao = sampleMap(ao, env::occlusionUv(standard ? shifted : i.texcoord10().zw, i.texcoord12().xy, i.texcoord11().zw)).x;
        s.normal = unpackNormal(sampleMap(normal, standard ? shifted : i.texcoord12().zw).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
