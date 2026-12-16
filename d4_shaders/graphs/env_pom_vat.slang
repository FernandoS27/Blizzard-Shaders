// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_parallaxocclusion_vertAnim_vat_rigid_body_dynamic`: the
// parallax-occluded world-dyed surface (EnvParallaxOcclusion) on the VAT
// props' UV sets, its height flippable by EnvInvert, its steps uncapped and
// without the HSV shift.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The height at @p uv as EnvInvert flips it, in the game's order.
float d4PomHeightInverted(float2 uv, float2 dx, float2 dy)
{
    float height = d4PomHeight(uv, dx, dy);
    return d4InvertBy(height, mat(EnvInvert));
}

/// The parallax's steps as d4PomSteps counts them, without the cap of 10.
int d4PomStepsUncapped(float cosine)
{
    float most = clamp(mat(EnvPomMaxSamples), 1.0, 32.0);
    float least = clamp(mat(EnvPomMinSamples), 1.0, 32.0);
    return min(max(int(floor(cosine * (least - most) + most)), 1), 32);
}

public struct EnvParallaxOcclusionVat : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv0 = i.texcoord11().xy, dx = d4DdxCoarse(uv0), dy = d4DdyCoarse(uv0);
        float height = mat(EnvPomHeight);

        float3 g = i.viewNormal(), viewTs = d4TangentView(-i.viewPosition(), i);
        float3 ray = float3(viewTs.x, -viewTs.y, viewTs.z);
        float invLen = rsqrt(dot(ray, ray));
        float rayZ = ray.z * invLen;
        float2 offset = ray.xy * height * invLen * (sqrt(1.0 - rayZ * rayZ) / rayZ);

        int steps = d4PomStepsUncapped(abs(g.z));
        float stepHeight = 1.0 / float(steps);
        float2 step = stepHeight * offset;
        float2 uv = uv0;
        float layer = 1.0, previous = 1.0, sampled = 1.0;
        for (int k = 0; k < steps; k++)
        {
            uv -= step;
            sampled = d4PomHeightInverted(uv, dx, dy);
            layer -= stepHeight;
            if (sampled > layer)
                break;
            previous = sampled;
        }
        float above = layer + stepHeight;
        float after = layer - sampled, before = above - previous;
        float hit = (before * layer - after * above) / ((before + 0.00100000005) - after);
        float2 shifted = uv0 - (1.0 - hit) * offset;

        float3 light = d4ViewToTangent(mul((float3x3)d4View(), float3(0.5, 0.5, 0.5)), i);
        float shadow;
        if (light.z < 0.0)
            shadow = 0.0;
        else
        {
            float3 toLight = float3(light.x, -light.y, light.z);
            float lightInvLen = rsqrt(dot(toLight, toLight));
            float lightZ = light.z * lightInvLen;
            int lightSteps = d4PomStepsUncapped(abs(lightZ));
            float lightStep = 1.0 / float(lightSteps);
            float2 march = toLight.xy * height * lightInvLen * (sqrt(1.0 - lightZ * lightZ) / lightZ) * lightStep;
            float penumbra = mat(EnvPomShadowPenumbra) * 0.00999999978;
            float hitHeight = d4PomHeight(shifted, dx, dy);
            float level = (hitHeight + 0.00100000005) + (hitHeight * -2.0 + 1.0) * mat(EnvInvert);
            float2 at = shifted;
            shadow = 1.0;
            for (int j = 0; j < lightSteps; j++)
            {
                at += march;
                float marchedHeight = d4PomHeightInverted(at, dx, dy);
                level += lightStep;
                if (level < marchedHeight)
                {
                    float depth = (1.0 - float(j) / float(lightSteps)) * (marchedHeight - level);
                    shadow = min(shadow, penumbra * ((1.0 - depth) / depth));
                }
            }
        }
        shadow = saturate((1.0 - mat(EnvPomShadowOpacity)) + shadow);

        bool standard = mat(StandardTextureUVType) == 0.0;
        float3 base = d4Sample(albedo, shifted).rgb;
        float3 dyed = d4WorldDye(base, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord13().xy);

        D4Surface s;
        s.albedo = (mat(EnvWorldDyeActive) > 0.5 ? dyed : base) * shadow;
        s.roughness = d4Sample(roughness, standard ? shifted : i.texcoord13().zw).x;
        s.metal = d4Sample(metal, standard ? shifted : i.texcoord10().xy).x;
        s.ao = d4Sample(ao, d4AoUv(standard ? shifted : i.texcoord10().zw, i.texcoord12().xy, i.texcoord11().zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, standard ? shifted : i.texcoord12().zw).xy);
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};
