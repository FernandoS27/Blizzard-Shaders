// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The refraction of the water laid over a height field (`height_field_water_1_layer_pbr_fwd`,
// pass 1 on layer 4; the later distortion passes, fork B): the scene under it moved by its normal
// map, which its flow map, its foam and what wades in it drag. Its vertex half is
// graphs/vertex/water_height_field.slang. Root: roots/vfx/screen_vector_ps.slang.

#include "prelude.slangh"

/// Where the water's vertex leaves its UV sets.
struct HeightFieldWaterLayout
{
    /// The normal's, over the world.
    [ForceInline] static float2 world(Interpolants i) { return i.texcoord7().xy; }
    /// The flow's and the foam's, on the field, each in the patch's tile of its atlas.
    [ForceInline] static float2 flow(Interpolants i) { return heightfield::inAtlas(heightfield::flowTile(), i.texcoord8().xy); }
    [ForceInline] static float2 foam(Interpolants i) { return heightfield::inAtlas(heightfield::foamTile(), i.texcoord9().xy); }
    /// The curls', over the world.
    [ForceInline] static float2 curl(Interpolants i) { return i.texcoord8().zw; }
};

namespace diablo4::water
{
/// How far the foam's curls drift a second.
static const float2 kFieldCurlDrift = float2(0.008, 0.012);
/// The mip of the force sim's map the water is pushed by.
static const float kFieldForceMip = 1.0;
/// How sharply the refraction ends where the water meets the scene.
static const float kFieldShoreSharpness = 4.0;

/// The flow that drags the field's normal at this pixel: the flow map's, with the foam's curls
/// where there is foam or something wades, and turned to what wades there as it does.
float2 fieldFlow(Interpolants i)
{
    float2 flow = toSigned(sampleMap(flowMap, HeightFieldWaterLayout.flow(i)).xy);
    float low = mat(EnvFlowMaskMin);
    float strong = smoothCurve(saturate((saturate(abs(flow.y) + abs(flow.x)) - low) / (1.0 - low)));
    float swirl = (mat(EnvFoam1WaterfallCurlFlowSpeed) - mat(EnvFoam1CurlFlowSpeed)) *
                      powExp2(strong, mat(EnvFlowInfluencePower)) + mat(EnvFoam1CurlFlowSpeed);

    float2 at = vertex::forceSimUv(worldPosition(i));
    float2 push = forceSimMap.SampleLevel(pigmentSampler, at, kFieldForceMip).xy * forceSimFade(at);
    float waded = saturate(length(push) * mat(EnvForceSimMultiplier));

    float2 curlAt = scene::time() * kFieldCurlDrift + HeightFieldWaterLayout.curl(i);
    float2 curl = toSigned(sampleMap(vfx::fieldCurlMap, curlAt).xy) * swirl;
    float foam = sampleMap(vfx::fieldFoamMap, HeightFieldWaterLayout.foam(i)).y;
    float2 stirred = curl * (waded + foam) + flow;
    return (float2(push.x, -push.y) - stirred) * waded + stirred;
}

/// The normal map's texel dragged along @p drag in two phases half a period apart, crossfaded.
float3 fieldNormal(float2 uv, float2 drag)
{
    float phase = scene::time() * mat(FlowSpeed);
    float phaseA = frac(phase), phaseB = frac(phase + 0.5);
    float3 a = sampleMap(vfx::fieldNormalMap, ((phaseB * mat(EnvNormal1Tiling)) * drag + uv) * 2.0).xyz;
    float3 b = sampleMap(vfx::fieldNormalMap, ((phaseA * mat(EnvNormal1Tiling)) * drag + uv) * 2.0).xyz;
    return lerp(b, a, abs((phaseA - 0.5) * 2.0));
}
} // namespace diablo4::water

/// The water's normal as the push, laid over the scene by its refraction factor, which goes to its
/// long shot's as the eye rises to IGC Long Shot Height, and gone at the shore.
public struct HeightFieldWaterPush : IScreenVectorGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 drag = water::fieldFlow(i) * -mat(FlowPower);
        float3 bend = toSigned(water::fieldNormal(HeightFieldWaterLayout.world(i), drag));
        float height = min(scene::vfxEyePosition().z / mat(IGCLongShotHeight), 1.0);
        float refraction = (mat(WaterFWDRefractionFactorLongShot) - mat(WaterFWDRefractionFactor)) * height +
                           mat(WaterFWDRefractionFactor);
        return float4(bend, powExp2(saturate(vfx::gapBehind(i)), water::kFieldShoreSharpness) * refraction);
    }
};
