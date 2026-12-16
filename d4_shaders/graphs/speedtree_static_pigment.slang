// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's foliage under a static pigment (`scene_def_gbuff_tree_8_alpha_pbr`).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `speed_tree_9_alpha_pbr`'s blended graph with a flat pigment
/// (StaticPigmentColor, its w the fade) for the map, the height measured up the
/// appearance's bounds (TEXCOORD7.z), the clutter fade in COLOR0.x and the
/// EnvDir blend unmasked. Maps in TEXCOORD8.xy, the dye mask in TEXCOORD9.xy.
public struct SpeedTree8AlphaStatic : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i)
    {
        float2 uv = i.texcoord8().xy, maskUv = i.texcoord9().xy;
        float height = (i.texcoord7().z - actor::boundsMin().z) / (actor::boundsMax().z - actor::boundsMin().z);
        float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        float2 rough = sampleMap(roughness, uv).xy;

        float4 base = sampleMap(albedo, uv);
        float3 color = speedtree::foliageDye(base.rgb, i, maskUv);
        float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float blend = env::facingMask(dir, viewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower)) * mat(EnvBlendOpacity);
        color = lerp(color, mat(EnvBlendColor).xyz, blend);

        float t = saturate((saturate(mat(SpeedTreeColorGradHeightBias) + height) - mat(PigmentGradientMin)) /
                           (mat(PigmentGradientMax) - mat(PigmentGradientMin)));
        float weight = saturate(smoothCurve(t) + mat(PigmentScalar)) * (mat(PigmentScalar) < 0.00999999978 ? 0.0 : 1.0);
        color = lerp(color, mat(StaticPigmentColor).xyz, weight);
        float3 gradient = lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz,
                               pow(height, mat(SpeedTreeColorGradRatioPower)));

        float alpha = speedtree::foliageFarAlpha(i, base.a);

        speedtree::Surface s;
        s.surface.albedo = speedtree::foliageHelltide(gradient * lerp(color, float3(weight, weight, weight), mat(DebugPigment)));
        s.surface.roughness = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
        s.surface.metal = 0.0;
        s.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        s.surface.normal = speedtree::foliageNormal(mapped);
        s.surface.emission = 0.0;
        s.surface.coverage = speedtree::clutterCoverageAt(i, mat(StaticPigmentColor), i.color0().x);
        s.surface.alpha = speedtree::thinnedFoliage(alpha);
        s.translucency = sampleMap(tex104, uv).rgb * mat(TranslucencyScale);
        s.translucent = true;
        return s;
    }
};
