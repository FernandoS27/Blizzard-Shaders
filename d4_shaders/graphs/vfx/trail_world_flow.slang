// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world-space trail along a flow map (V5 round 2, fork T2),
// `vfx_ropeOrTrail_uber_worldSpace_lit_pbr_pbrTex_flowmap`: the world-space trail's maps
// (graphs/vfx/trail_world.slang), each read twice along the flow (`88`, on the distortion's
// pairs) half a period apart and the reads blended, with no distortion, navmesh or second
// noise; the colour from the gradient, dyed along the shaped alpha, faded by the depth. Its
// root is roots/vfx/particle_ps.slang; its vertex graph graphs/vertex/vfx/trail_world.slang.

#include "prelude.slangh"

__include "graphs/vfx/trail_world";

namespace diablo4::vfx
{
/// The shape map's cut along the flow.
public static const float kFlowShapeCutoff = 0.0039;

/// The dissolve map's UV by its UV type @p type (TrailUvType): worldTrailUv's, but none past
/// the per-meter set.
public float2 boundedTrailUv(Interpolants i, float type, float2 fromWorld, int perMeterSet, int base)
{
    if (type == TrailUvType.World)
        return fromWorld;
    if (type == TrailUvType.Trail)
        return vfxPair(i, base);
    if (type == TrailUvType.PerMeter)
        return vfxPair(i, perMeterSet);
    return float2(0.0, 0.0);
}
} // namespace diablo4::vfx

/// The flow map's two phases half a period apart, at Flow Speed: a map's UV moved back along
/// the flow (by Flow Power and the map's own power) at each, and the two reads blended by the
/// first phase's distance from its middle.
public struct VfxTrailFlow
{
    float2 stepA, stepB;
    float weight;

    public static VfxTrailFlow make(Interpolants i)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVFlowMap), D4_VFX_PAIR_distortionPM, D4_VFX_PAIR_distortion);
        float2 along = toSigned(sampleMap(flowMap, uv).xy) * -mat(FlowPower);
        float t = scene::time() * mat(FlowSpeed);
        VfxTrailFlow f;
        f.stepA = frac(t) * along;
        f.stepB = frac(t + 0.5) * along;
        f.weight = abs((frac(t) - 0.5) * 2.0);
        return f;
    }

    public float2 atA(float2 uv, float power) { return uv + stepA * power; }
    public float2 atB(float2 uv, float power) { return uv + stepB * power; }
    public float blend(float b, float a) { return (b - a) * weight + a; }

    /// Two tangent-space normals' blend scaled by Normal Intensity about +z (normalIntensity),
    /// z taken to 0 before the blend as the game sums it.
    public float3 blendNormal(float3 b, float3 a)
    {
        float3 moved = (b - a) * weight;
        return float3((moved.x + a.x) * mat(NormalIntensity), (moved.y + a.y) * mat(NormalIntensity),
                      ((a.z - 1.0) + moved.z) * mat(NormalIntensity) + 1.0);
    }

    /// Map @p map's x at @p uv on sampler @p s, read along the flow by @p power.
    public float read(Texture2D<float4> map, SamplerState s, float2 uv, float power)
    {
        return blend(sampleMapWith(map, s, atB(uv, power)).x, sampleMapWith(map, s, atA(uv, power)).x);
    }
};

/// The world-space trail along the flow: its maps on the world's UV or the trail's sets, read
/// along the flow, the gradient's colour dyed along the shaped alpha and remapped, lit per
/// pixel under the fog.
public struct VfxTrailWorldFlowForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float2 ground = vfx::trailGround(P);
        float2 world = VfxTrailWorldLayout.world(i, ground);
        VfxTrailFlow flow = VfxTrailFlow.make(i);

        float2 dissolveUv = vfx::boundedTrailUv(i, mat(DissolveMaskUVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_dissolve, world),
                                                D4_VFX_PAIR_dissolvePM, D4_VFX_PAIR_dissolve);
        float dissolveMap = flow.read(vfx::dissolveMap, vfxNoiseSampler, dissolveUv, mat(DecalDissolveFlowmapPower));
        float2 shapeUv = vfx::worldTrailUv(i, mat(Alpha1UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_shape, world),
                                           D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        float shape = flow.read(vfx::shapeMap, vfxNoiseSampler, shapeUv, mat(DecalShapeMaskFlowmapPower));
        float2 noise1Uv = vfx::worldTrailUv(i, mat(Noise1UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_noise1, world),
                                            D4_VFX_PAIR_noise1PM, D4_VFX_PAIR_noise1);
        float noise1 = flow.read(vfx::noiseMap1, vfxNoiseSampler, noise1Uv, mat(DecalNoiseFlowmapPower));
        portableClip(shape - vfx::kFlowShapeCutoff);

        float dissolve = vfx::uberDissolve(VfxLayout.dissolveAmount(i), dissolveMap);
        float shaped = saturate((noise1 * shape) * mat(AlphaShapeNoiseMultiplier));
        float3 color = VfxTrailWorldColorGradient.color<VfxRopeDistortionOff>(i, world, float2(0.0, 0.0), shaped, dissolve);
        float3 albedo = saturate(vfxHostileTint(vfx::uberRecolor(color, shaped * dissolve)));

        float exposure = viewExposure();
        float alpha = saturate(VfxTrailWorldColorGradient.alphaShape(shape, towardOne(noise1, mat(Noise1AlphaLerpToWhite)))) *
                      dissolve;
        float gap = forward::depthGap(P.z, i.position().xy);
        alpha = saturate((alpha * forward::exposureAlpha(exposure)) * forward::softFade(gap, mat(AlphaSoftDistance)));
        alpha = forward::thresholded(saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w);

        float2 maskUv = vfx::worldTrailUv(i, mat(EmissiveUVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_mask, world),
                                          D4_VFX_PAIR_maskPM, D4_VFX_PAIR_mask);
        float glow = flow.read(emissiveMaskMap, vfxNoiseSampler, maskUv, mat(DecalEmissiveFlowmapPower)) *
                     VfxRopeLayout.values(i).x;
        glow = mat(RemotePlayerAlphaFadeValue) * (glow / exposure);

        float2 normalUv = vfx::worldTrailUv(i, mat(Normal1UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_normal, world),
                                            D4_VFX_PAIR_normalPM, D4_VFX_PAIR_normal);
        float3 normalB = unpackNormal(sampleMap(vfx::normalMap, flow.atB(normalUv, mat(DecalNormalFlowmapPower))).xy);
        float3 normalA = unpackNormal(sampleMap(vfx::normalMap, flow.atA(normalUv, mat(DecalNormalFlowmapPower))).xy);
        float3 n = flow.blendNormal(normalB, normalA);
        float2 roughnessUv = vfx::worldTrailUv(i, mat(Roughness1UVTypeRopeOrTrail), uvTransform(D4_VFX_WORLD_roughness, world),
                                               D4_VFX_PAIR_roughnessPM, D4_VFX_PAIR_roughness);
        float roughness = saturate(mat(Roughness) *
                                   flow.read(vfx::roughnessMap, vfxNoiseSampler, roughnessUv, mat(DecalRoughnessFlowmapPower)));
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), normalize(-P), albedo,
                                                 saturate(mat(Metalness)), roughness);
        float3 lit = pixellight::shade(px, albedo * glow, vfxNoiseSampler);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha * mat(RemotePlayerAlphaFadeValue));
    }
};
