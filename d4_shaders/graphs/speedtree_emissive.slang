// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's emissive foliage (`speed_tree_8_alpha_emissive_pbr`, one program
// with 9's): the alpha foliage glowing by a mask, brighter or dimmer near the
// player, the glow and its colour pushed by a force-sim map projected over the world.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

#ifdef D4_VK_BINDINGS
#define D4_SPEEDTREE_EMISSIVE_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_SPEEDTREE_EMISSIVE_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex191
#define D4_T_tex191 t0
#endif
/// The force-sim map: a push in xy over the world, as CBOther 46-49 project it.
D4_SPEEDTREE_EMISSIVE_ROLE(191)

/// The force sim's push at @p world: its length, faded out over the map's
/// outer tenth, by EnvForceSimMultiplier; negative where EnvForceSimMaskInvert says.
float d4ForceSim(float3 world)
{
    float4 q = mul(float4x4(gOther[46], gOther[47], gOther[48], gOther[49]), float4(world, 1.0));
    float2 uv = q.xy / q.w;
    float2 edge = saturate((abs(uv * 2.0 - 1.0) - 0.899999976) * asfloat(0x411FFFFEu));
    // Read with the pigment's sampler: the programs bind one sampler there.
    float2 push = tex191.SampleLevel(pigmentSampler, uv, 1.0).xy * ((1.0 - edge.y) * (1.0 - edge.x));
    return (mat(EnvForceSimMaskInvert) > 0.5 ? -1.0 : 1.0) *
           saturate(sqrt(push.x * push.x + push.y * push.y) * mat(EnvForceSimMultiplier));
}

/// The glow's scale by the distance to the player: far to close intensity over
/// EmissiveToPlayerDistance (reversed where EnvPlayerProximityMaskInvert says),
/// by EmissiveDistanceToPlayer.
float d4PlayerProximity(D4Interpolants i)
{
    float4x4 v = d4InverseView();
    float3 d = (float3(v[0].w, v[1].w, v[2].w) - d4PlayerPosition()) + d4ViewToWorld(i.viewPosition());
    float near = min(sqrt(d.x * d.x + d.y * d.y + d.z * d.z) / mat(EmissiveToPlayerDistance), 1.0);
    float t = mat(EnvPlayerProximityMaskInvert) > 0.5 ? near : 1.0 - near;
    return mat(EmissiveDistanceToPlayer) *
               ((mat(EmissiveDistanceToPlayerFarIntensity) - 1.0) +
                (mat(EmissiveDistanceToPlayerCloseIntensity) - mat(EmissiveDistanceToPlayerFarIntensity)) * t) +
           1.0;
}

/// Maps in TEXCOORD12.xy, the dye mask in TEXCOORD8.zw, the emissive colour map
/// in TEXCOORD8.xy, the emissive mask in TEXCOORD9.xy, the pigment's projection in
/// TEXCOORD10, the clutter fade in TEXCOORD11.x. The alpha as `speed_tree_9_alpha_pbr`'s.
D4SpeedTreeSurface d4SpeedTreeEmissive(D4Interpolants i, bool blended)
{
    float2 uv = i.texcoord12().xy, maskUv = i.texcoord8().zw;
    float4 pigment = d4PigmentAt(i.texcoord10());
    float height = i.texcoord1().w;
    float3 mapped = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
    float2 rough = d4Sample(roughness, uv).xy;

    float4 base = d4Sample(albedo, uv);
    float3 color = d4FoliageDye(base.rgb, i, maskUv);
    float roughnessValue = rough.x;
    if (blended)
    {
        float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
        float blend = mat(EnvBlendOpacity) * d4Sample(worldDyeMask, maskUv).x *
                      d4FacingMask(dir, d4ViewToWorld(mapped), mat(EnvBlendBias), mat(EnvBlendPower));
        color = lerp(color, mat(EnvBlendColor).xyz, blend);
        roughnessValue = lerp(rough.x, saturate(rough.x * mat(EnvRoughnessMultiplier)), blend);
    }
    float weight = d4PigmentWeight(height);
    color = lerp(color, pigment.rgb, weight);
    color = d4FoliageHelltide(d4FoliageGradient(height) * lerp(color, float3(weight, weight, weight), mat(DebugPigment)));

    float proximity = d4PlayerProximity(i);
    float mask = d4Sample(tex86, i.texcoord9().xy).x;
    float glow = mask * mat(EmissiveTextureMultiplier) * mat(EmissiveMultiplier) * proximity;
    float colorShare = mat(EmissiveColorLerp) * mask * proximity;
    if (mat(EnvUseSpeedTreeEmissiveForceSim) > 0.5)
    {
        float force = d4ForceSim(d4WorldPosition(i));
        glow = max(force + glow, 0.0);
        colorShare = max(force + colorShare, 0.0);
    }
    float3 sourced = d4Sample(tex11, i.texcoord8().xy).rgb;
    float3 glowColor = mat(EmissiveColorSource) == 1.0 ? sourced : mat(EmissiveColor).xyz;

    float close = saturate((-30.0 - i.viewPosition().z) * 0.100000001);
    float alpha = lerp(mat(AlphaScalar), 1.29999995, close * close * (3.0 - close * 2.0)) * base.a;

    D4SpeedTreeSurface t;
    t.surface.albedo = lerp(color, glowColor, colorShare);
    t.surface.roughness = roughnessValue;
    t.surface.metal = 0.0;
    t.surface.ao = lerp(1.0, rough.y, mat(EnvAOInfluence));
    t.surface.normal = d4FoliageNormal(mapped);
    t.surface.emission = glow;
    t.surface.coverage = d4ClutterCoverageAt(i, pigment, i.texcoord11().x);
    t.surface.alpha = alpha * -0.449999988 * d4NamedGlobal(kFoliageThinning) + alpha;
    t.translucency = d4Sample(tex104, uv).rgb * mat(TranslucencyScale);
    t.translucent = true;
    return t;
}

public struct SpeedTreeEmissive<let kBlended : bool> : ID4SpeedTreeGraph
{
    public static D4SpeedTreeSurface evaluate(D4Interpolants i) { return d4SpeedTreeEmissive(i, kBlended); }
};
