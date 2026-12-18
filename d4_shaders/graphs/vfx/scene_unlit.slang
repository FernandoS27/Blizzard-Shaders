// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' unlit forward surfaces (V5 round 3, fork H): `scene_fwd_unlit_basic` and
// `IGC_scene_fwd_unlit_fog_control`, the albedo over the view's exposure, glowing by the
// emissive mask and the AO, dithered out by the vertex fade, the cinematic's form fogged first;
// the edit mode's gizmo, a flat fogged colour; the videos' black screen; bad data's magenta.
// Root: roots/vfx/forward_velocity_ps.slang (bad data: roots/vfx/particle_ps.slang).

#include "prelude.slangh"

/// Where the scenes' unlit vertex programs leave the maps' UV: TEXCOORD7.xy.
public struct VfxSceneUnlitUvs
{
    [ForceInline] public static float2 maps(Interpolants i) { return i.texcoord7().xy; }
};

namespace diablo4::vfx
{
/// The least exposure the scenes' unlit programs divide by.
public static const float kSceneExposureFloor = 0.0001;

/// @p color over the view's exposure, at least kSceneExposureFloor.
public float3 sceneUnexposed(float3 color) { return (1.0 / max(viewExposure(), kSceneExposureFloor)) * color; }

/// @p color glowing by @p glow, as much as the emission scale lets it.
public float3 sceneGlowing(float3 color, float glow) { return (glow * color) * scene::emissionScale() + color; }
} // namespace diablo4::vfx

/// `scene_fwd_unlit_basic`: the albedo over the exposure, glowing by the emissive mask (by
/// emissive multiplier) where the AO lets it; its alpha the albedo's.
public struct VfxSceneUnlit : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 uv = VfxSceneUnlitUvs.maps(i);
        float mask = sampleMap(emissiveMaskMap, uv).x;
        float4 base = sampleMap(albedo, uv);
        if (!fadeKept(i))
            discard;
        float glow = sampleMap(ao, uv).x * (mask * mat(EmissiveMultiplier));
        return float4(vfx::sceneGlowing(vfx::sceneUnexposed(base.rgb), glow), base.a);
    }
};

/// `IGC_scene_fwd_unlit_fog_control`: the albedo over the exposure, dimmed by emissive
/// multiplier (0..1) and fogged as the effects fog, the fog then taken back as far as Env
/// Distance Fog Effect by the albedo's alpha (raised to Power) says; it glows as the basic
/// form does, the glow scaled by the AO after the colour. Opaque.
public struct VfxSceneUnlitFog : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 uv = VfxSceneUnlitUvs.maps(i);
        float4 base = sampleMap(albedo, uv);
        float weight = saturate(mat(EmissiveMultiplier));
        float3 color = vfx::sceneUnexposed(base.rgb);
        float unfog = powExp2(mat(EnvDistanceFogEffect) * base.a, mat(Power));
        float3 viewPos = i.viewPosition();
        float3 world = mul(scene::inverseView(), float4(viewPos, 1.0)).xyz;
        float3 fogged = forward::fogged(color * weight, vfx::blendFogDistance(world), 1.0, viewPos);
        float mask = sampleMap(emissiveMaskMap, uv).x;
        if (!fadeKept(i))
            discard;
        float occlusion = sampleMap(ao, uv).x;
        float3 kept = ((color - fogged) + (fogged - color) * unfog) * weight + fogged;
        float3 glow = ((mask * mat(EmissiveMultiplier)) * kept) * occlusion;
        return float4(glow * scene::emissionScale() + kept, 1.0);
    }
};

/// `scene_fwd_editModeGizmo`: Color, over the exposure where Exposure Compensation Enabled;
/// fogged, opaque.
public struct VfxEditGizmo : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 color = mat(Color).xyz;
        color = matOn(ExposureCompensationEnabled) ? color / viewExposure() : color;
        return float4(VfxBlendFogPlain.apply(i, color), 1.0);
    }
};

/// `BVid_BlackScreen`: black, opaque.
public struct VfxBlackScreen : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i) { return float4(0.0, 0.0, 0.0, 1.0); }
};

/// `Axe Bad Data`: magenta, opaque: what a draw whose data is bad shows.
public struct VfxBadData : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i) { return float4(1.0, 0.0, 1.0, 1.0); }
};
