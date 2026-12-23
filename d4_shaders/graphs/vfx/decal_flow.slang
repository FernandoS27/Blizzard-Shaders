// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effect decals along a flow map (V7), `vfx_decal_uber_*_flowmap*`: the uber
// (graphs/vfx/decal.slang) with the maps a permutation picks read twice along the flow (`88`)
// and blended, as the world-space trail's are (graphs/vfx/trail_world_flow.slang). The lit ones
// lie on the world's UV as well (graphs/vfx/decal_world.slang). The drifting ones of
// `vfx_decal_flowMap_lit_normal_environment` are in graphs/vfx/decal_drift.slang.

#include "prelude.slangh"

__include "graphs/vfx/decal_world";
__include "graphs/vfx/trail_world_flow";

/// The maps a permutation moves along the flow, as bits.
public enum VfxDecalFlows
{
    Dissolve = 1,
    Shape = 2,
    Noise = 4,
    Color = 8,
    Emissive = 16,
    Normal = 32,
    Roughness = 64,
}

/// Every map across the decal (the unlit ones).
public struct VfxDecalRouteAcross : IVfxDecalRoute
{
    public static bool onWorld(int set) { return false; }
};

/// By the lit ones' UV types, whose 0 is the world.
public struct VfxDecalRouteFlow : IVfxDecalRoute
{
    public static bool onWorld(int set)
    {
        if (set == D4_VFX_PAIR_dissolve)
            return mat(DissolveMaskUVType) == TrailUvType.World;
        if (set == D4_VFX_PAIR_shape)
            return mat(Alpha1UVType) == TrailUvType.World;
        if (set == D4_VFX_PAIR_noise1)
            return mat(Noise1UVType) == TrailUvType.World;
        if (set == D4_VFX_PAIR_color)
            return mat(Color1UVType) == TrailUvType.World;
        if (set == D4_VFX_PAIR_emissive)
            return mat(EmissiveUVType) == TrailUvType.World;
        if (set == D4_VFX_PAIR_normal)
            return mat(Normal1UVType) == TrailUvType.World;
        if (set == D4_VFX_PAIR_roughness)
            return mat(Roughness1UVType) == TrailUvType.World;
        return false;
    }
};

/// The decal's flow: its map lies across the decal, or on the world where World Space UV says so.
public VfxTrailFlow vfxDecalFlow(DecalPixel p)
{
    float2 uv = matOn(WorldSpaceUV) ? float2(mat(UvScaleGlobalU) * p.world.x, mat(UvScaleGlobalV) * p.world.y) :
                                      p.uv(D4_VFX_PAIR_flow);
    float2 along = toSigned(sampleMap(flowMap, uv).xy) * -mat(FlowPower);
    float t = scene::time() * mat(FlowSpeed);
    VfxTrailFlow f;
    f.stepA = frac(t) * along;
    f.stepB = frac(t + 0.5) * along;
    f.weight = abs((frac(t) - 0.5) * 2.0);
    return f;
}

/// A decal's maps, laid out by R, those of kFlows (VfxDecalFlows) along the flow.
public struct VfxDecalFlowMaps<R : IVfxDecalRoute, let kFlows : int>
{
    public VfxDecalGround ground;
    public VfxTrailFlow flow;

    static bool flows(VfxDecalFlows map) { return (kFlows & int(map)) != 0; }

    /// Map @p map's x at @p uv, along the flow by @p power if it is one of the @p moved.
    float read(Texture2D<float4> map, float2 uv, VfxDecalFlows moved, float power)
    {
        return flows(moved) ? flow.read(map, vfxNoiseSampler, uv, power) : sampleMapWith(map, vfxNoiseSampler, uv).x;
    }
    public float2 uv(int set) { return ground.laid<R>(set).uv(set); }

    public float dissolve() { return dissolveAt(uv(D4_VFX_PAIR_dissolve)); }
    /// The alpha's, which its UV type leaves across the decal.
    public float dissolveAcross() { return dissolveAt(ground.pixel.uv(D4_VFX_PAIR_dissolve)); }
    float dissolveAt(float2 at) { return read(vfx::dissolveMap, at, VfxDecalFlows.Dissolve, mat(DecalDissolveFlowmapPower)); }
    /// Noise 1 (x) and, where N has it, 2 (y).
    public float2 noise<N : IVfxDecalNoise>()
    {
        float2 noise = 0.0;
        noise.x = read(vfx::noiseMap1, uv(D4_VFX_PAIR_noise1), VfxDecalFlows.Noise, mat(DecalNoiseFlowmapPower));
        if (N.kTwo)
            noise.y = read(vfx::noiseMap2, uv(D4_VFX_PAIR_noise2), VfxDecalFlows.Noise, mat(DecalNoiseFlowmapPower));
        return noise;
    }
    /// The shape, the decal cut where it is empty.
    public float shape()
    {
        float shape = read(vfx::shapeMap, uv(D4_VFX_PAIR_shape), VfxDecalFlows.Shape, mat(DecalShapeMaskFlowmapPower));
        portableClip(shape - vfx::kFlowShapeCutoff);
        return shape;
    }
    public float3 color()
    {
        float2 at = uv(D4_VFX_PAIR_color);
        if (!flows(VfxDecalFlows.Color))
            return sampleMapWith(vfx::colorMap, vfxNoiseSampler, at).xyz;
        float3 b = sampleMapWith(vfx::colorMap, vfxNoiseSampler, flow.atB(at, mat(DecalColorFlowmapPower))).xyz;
        float3 a = sampleMapWith(vfx::colorMap, vfxNoiseSampler, flow.atA(at, mat(DecalColorFlowmapPower))).xyz;
        return (b - a) * flow.weight + a;
    }
    /// The decal's glow by the emissive mask (`86`).
    public float glow()
    {
        return read(emissiveMaskMap, uv(D4_VFX_PAIR_emissive), VfxDecalFlows.Emissive, mat(DecalEmissiveFlowmapPower)) *
               decal::glow();
    }
    public float roughness()
    {
        return mat(Roughness) * read(vfx::roughnessMap, uv(D4_VFX_PAIR_roughness), VfxDecalFlows.Roughness,
                                     mat(DecalRoughnessFlowmapPower));
    }
    /// In tangent space, by Normal Intensity.
    public float3 normal()
    {
        float2 at = uv(D4_VFX_PAIR_normal);
        if (!flows(VfxDecalFlows.Normal))
            return vfx::normalIntensity(unpackNormal(sampleMap(vfx::normalMap, at).xy));
        float3 b = unpackNormal(sampleMap(vfx::normalMap, flow.atB(at, mat(DecalNormalFlowmapPower))).xy);
        float3 a = unpackNormal(sampleMap(vfx::normalMap, flow.atA(at, mat(DecalNormalFlowmapPower))).xy);
        return flow.blendNormal(b, a);
    }
};

/// The uber's paint along the flow: noises N, cut by M; its colour its own map's where kMapped,
/// else the gradient's.
public struct VfxDecalFlowPaint<N : IVfxDecalNoise, let kMapped : bool, M : IVfxDecalMask>
{
    public static VfxDecalPaint paint<R : IVfxDecalRoute, let kFlows : int>(VfxDecalFlowMaps<R, kFlows> at)
    {
        float amount = decal::dissolveAmount();
        float2 noise = at.noise<N>();
        float shape = at.shape();
        float3 color;
        float shown;
        if (kMapped)
        {
            color = at.color();
            shown = saturate((shape * N.whitened(noise)) * mat(AlphaShapeNoiseMultiplier));
        }
        else
        {
            float shaped = VfxDecalShapeCut.gradient(shape, N.even(noise));
            float u = (shaped * vfx::uberDissolve(amount, at.dissolve()) - shaped) * mat(ColorDissolveInfluence) + shaped;
            color = sampleMapWith(vfx::colorMap, vfxShapeSampler, float2(u, 1.0 - decal::gradientV())).xyz;
            shown = saturate((shape * mat(AlphaShapeNoiseMultiplier)) * N.whitened(noise));
        }
        VfxDecalPaint o;
        o.color = vfxHostileTint(vfx::damageRemap(vfx::grade(color * decal::color())));
        o.edge = ((shown * vfx::uberDissolve(amount, at.dissolveAcross())) * M.swipe(at.ground.pixel)) * mat(AlphaBrightnessGlobal);
        o.alpha = M.finish(at.ground.pixel, saturate(o.edge));
        return o;
    }
};

/// The lit uber along the flow, on the world's UV.
public struct VfxDecalFlowWorld<let kFlows : int, let kMapped : bool> : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        VfxDecalFlowMaps<VfxDecalRouteFlow, kFlows> at;
        at.ground = VfxDecalGround(p, i);
        at.flow = vfxDecalFlow(p);
        VfxDecalPaint paint = VfxDecalFlowPaint<VfxDecalNoiseOne, kMapped, VfxDecalMaskGrounded>.paint(at);
        DecalSurface s;
        s.albedo = paint.color;
        s.roughness = at.roughness();
        s.metal = gbuffer::encodeMetal(mat(Metalness));
        s.ao = 1.0;
        s.normal = decal::viewNormal(i, at.normal());
        s.emission = mat(RemotePlayerAlphaFadeValue) * (decal::maskedGlow(at.glow(), paint.alpha) / viewExposure());
        s.alpha = paint.alpha;
        return s;
    }
};

/// The unlit uber along the flow.
public struct VfxDecalFlowUnlit<let kFlows : int, N : IVfxDecalNoise, let kMapped : bool> : IVfxDecalForwardGraph
{
    public static float4 evaluate(DecalPixel p, Interpolants i)
    {
        VfxDecalFlowMaps<VfxDecalRouteAcross, kFlows> at;
        at.ground = VfxDecalGround(p);
        at.flow.stepA = 0.0;
        at.flow.stepB = 0.0;
        at.flow.weight = 0.0;
        if (kFlows != 0)  // else the material has no flow map
            at.flow = vfxDecalFlow(p);
        VfxDecalPaint paint = VfxDecalFlowPaint<N, kMapped, VfxDecalMaskSwiped>.paint(at);
        float glow = mat(RemotePlayerAlphaFadeValue) * decal::maskedGlow(at.glow(), paint.alpha);
        float3 color = paint.color / viewExposure();
        return float4((glow * color) * scene::emissionScale() + color, paint.alpha);
    }
};

/// `_flowmap_parallax`'s world UV at world point @p ground: VfxTrailWorldLayout.world's, turned by
/// the axis @p axis (zw), of which its box hands one to the surface maps and one to the shape.
float2 vfxDecalTurnedWorld(float4 axis, float2 ground)
{
    float2 scaled = float2(mat(WorldSpaceTextureScale) * ground.x, mat(WorldSpaceTextureScale) * ground.y);
    float angle = atan2(axis.w, axis.z);
    float c = cos(angle), s = sin(angle);
    float2 turned = float2(mad(scaled.y, c, -(scaled.x * s)), mad(scaled.y, s, c * scaled.x));
    return mat(WorldSpaceUVMode) == WorldUvMode.Turned ? turned : scaled;
}

/// `_flowmap_parallax`: one set of surface maps on the world, sunk against the view by the colour
/// map's height (w) and all but the cuts moved along the flow, glowing toward Emissive Color.
public struct VfxDecalFlowSunk : IVfxDecalGraph
{
    /// The surface maps' UV, Parallax Height deep.
    static float2 sunk(DecalPixel p, Interpolants i)
    {
        float2 world = vfxDecalTurnedWorld(i.texcoord(D4_VFX_WORLD_AT), p.world.xy);
        float2 uv = decal::uv(D4_VFX_PAIR_color, mat(ColorUVType) == TrailUvType.Trail ? p.across : world);
        float3 outward = VfxDecalLayout.outward(i);
        float4 tangent = VfxDecalLayout.tangent(i);
        // Through the frame decal::viewNormal turns the normal by.
        float3 eye = mul(float3x3(tangent.xyz, cross(outward, tangent.xyz) * tangent.w, outward), -p.viewPosition);
        float toward = rsqrt(dot(eye, eye));
        float depth = mat(ParallaxHeight) * (sampleMap(albedo, uv).w - 1.0);
        return float2((depth * eye.x) * toward + uv.x, uv.y - (depth * eye.y) * toward);
    }

    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float2 uv = sunk(p, i);
        VfxTrailFlow flow = vfxDecalFlow(p);
        float keep = vfx::uberDissolve(decal::dissolveAmount(), sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv).x);
        float mask = flow.blend(sampleMap(emissiveMaskMap, flow.atB(uv, mat(DecalEmissiveFlowmapPower))).x,
                                sampleMap(emissiveMaskMap, flow.atA(uv, mat(DecalEmissiveFlowmapPower))).x);
        float3 colorB = sampleMap(albedo, flow.atB(uv, mat(DecalColorFlowmapPower))).xyz;
        float3 colorA = sampleMap(albedo, flow.atA(uv, mat(DecalColorFlowmapPower))).xyz;
        float3 color = (colorB - colorA) * flow.weight + colorA;
        color = (mat(EmissiveColor).xyz - color) * (mat(EmissiveColorLerp) * mask) + color;
        float swipe = decalcut::swiped(decal::strength(), sampleMap(vfx::alphaSwipeMap, uv).x);

        float2 world = vfxDecalTurnedWorld(i.texcoord(D4_VFX_WORLD_AT + 1), p.world.xy);
        float2 shapeUv = decal::uv(D4_VFX_PAIR_shape, mat(Alpha1UVType) == TrailUvType.Trail ? p.across : world);
        float shape = sampleMapWith(vfx::shapeMap, vfxNoiseSampler, shapeUv).x;
        portableClip(shape - vfx::kFlowShapeCutoff);
        float alpha = vfxDecalGrounded(p, saturate(((keep * shape) * swipe) * mat(AlphaBrightnessGlobal)));

        float3 normalB = unpackNormal(sampleMap(normal, flow.atB(uv, mat(DecalNormalFlowmapPower))).xy);
        float3 normalA = unpackNormal(sampleMap(normal, flow.atA(uv, mat(DecalNormalFlowmapPower))).xy);
        float roughB = sampleMap(roughness, flow.atB(uv, mat(DecalRoughnessFlowmapPower))).x;
        float roughA = sampleMap(roughness, flow.atA(uv, mat(DecalRoughnessFlowmapPower))).x;

        DecalSurface s;
        s.albedo = vfxHostileTint(vfx::damageRemap(vfx::grade(color * decal::color())));
        s.roughness = mat(Roughness) * flow.blend(roughB, roughA);
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = decal::viewNormal(i, flow.blendNormal(normalB, normalA));
        s.emission = mat(RemotePlayerAlphaFadeValue) * (decal::maskedGlow(mask * decal::glow(), alpha) / viewExposure());
        s.alpha = alpha;
        return s;
    }
};
