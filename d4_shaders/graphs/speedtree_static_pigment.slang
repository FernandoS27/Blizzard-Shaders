// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's foliage under a static pigment (`scene_def_gbuff_tree_8_alpha_pbr`).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `speed_tree_9_alpha_pbr`'s blended graph with a flat pigment
/// (StaticPigmentColor, its w the fade) for the map, the height measured up the
/// appearance's bounds (TEXCOORD7.z), the clutter fade in COLOR0.x and the
/// EnvDir blend unmasked. Maps in TEXCOORD8.xy, the dye mask in TEXCOORD9.xy.
public struct SpeedTree8AlphaStatic : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord8().xy, maskUv = i.texcoord9().xy;
        float height = (i.texcoord7().z - d4BoundsMin().z) / (d4BoundsMax().z - d4BoundsMin().z);
        float3 mapped = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
        float2 rough = d4Sample(roughness, uv).xy;

        float4 base = d4Sample(albedo, uv);
        float3 color = d4FoliageDye(base.rgb, i, maskUv);
        float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float blend = d4FacingMask(dir, d4ViewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower)) * mat(EnvBlendOpacity);
        color = lerp(color, mat(EnvBlendColor).xyz, blend);

        float t = saturate((saturate(mat(SpeedTreeColorGradHeightBias) + height) - mat(PigmentGradientMin)) /
                           (mat(PigmentGradientMax) - mat(PigmentGradientMin)));
        float weight = saturate(t * t * (3.0 - t * 2.0) + mat(PigmentScalar)) * (mat(PigmentScalar) < 0.00999999978 ? 0.0 : 1.0);
        color = lerp(color, mat(StaticPigmentColor).xyz, weight);
        float3 gradient = lerp(mat(SpeedTreeColorGradBaseColor).xyz, mat(SpeedTreeColorGradTopColor).xyz,
                               pow(height, mat(SpeedTreeColorGradRatioPower)));

        float close = saturate((-30.0 - i.viewPosition().z) * 0.100000001);
        float alpha = lerp(mat(AlphaScalar), 1.29999995, close * close * (3.0 - close * 2.0)) * base.a;

        D4SpeedTreeSurface s;
        s.surface.albedo = d4FoliageHelltide(gradient * lerp(color, float3(weight, weight, weight), mat(DebugPigment)));
        s.surface.roughness = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
        s.surface.metal = 0.0;
        s.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
        s.surface.normal = d4FoliageNormal(mapped);
        s.surface.emission = 0.0;
        s.surface.coverage = d4ClutterCoverageAt(i, mat(StaticPigmentColor), i.color0().x);
        s.surface.alpha = alpha * -0.449999988 * d4NamedGlobal(kFoliageThinning) + alpha;
        s.translucency = d4Sample(tex104, uv).rgb * mat(TranslucencyScale);
        s.translucent = true;
        return s;
    }
};
