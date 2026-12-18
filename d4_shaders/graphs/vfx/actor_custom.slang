// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The treasure goblin's and the invasion's portal surfaces (V5 round 3, fork U): materials of
// their own drawn forward on the skinned actor, each its own colour, alpha and glow
// (IVfxCustomBody) over the uber's forward tail: the vertex colour, the tint and the recolour,
// the forward alpha, the hostile tint, the exposure, Helltide's water and the emission, the fog.
// The mesh's UV pairs ride TEXCOORD8 on (VfxCustomUvs), its first UV set TEXCOORD7. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// The surfaces' UV pairs, as their vertex program packs them, and the mesh's first UV set.
public struct VfxCustomUvs
{
    float2 uv0, pair0, pair1, pair2, pair3, pair7;
    [ForceInline] __init(Interpolants i)
    {
        uv0 = i.texcoord7().xy;
        pair0 = i.texcoord8().xy;
        pair1 = i.texcoord8().zw;
        pair2 = i.texcoord9().xy;
        pair3 = i.texcoord9().zw;
        pair7 = i.texcoord11().zw;
    }
};

/// A surface's own colour (before the vertex's, the tint and the recolour), alpha and glow
/// (before the actor's emissive value).
public interface IVfxCustomBody
{
    static float3 color(Interpolants i, VfxCustomUvs uv, float3 values);
    static float shaped(Interpolants i, VfxCustomUvs uv, float3 values);
    /// Whether the colour takes an emission.
    static bool glows() { return true; }
    static float glow(Interpolants i, VfxCustomUvs uv, float3 values);
    /// Helltide's water colour over the shape's alpha @p shaped.
    static float3 sea(float shaped) { return vfx::darkenedSea(shaped); }
}

namespace diablo4::custom
{
/// Helltide's water wholly darkened: what the 0.4 darkening keeps of it.
static const float kWaterKept = 0.6;

/// The colour gradient (the colour map) at @p u, down the actor's gradient V.
float3 gradient(float u, float3 values)
{
    return sampleMapWith(vfx::colorMap, vfxNoiseSampler, float2(u, 1.0 - mat(ColorGradientV) * values.z)).xyz;
}

/// vfxBlendColor over Helltide's water colour @p sea, with an emission where @p glows.
float3 lit(float3 recolored, float3 sea, float glow, bool glows, float exposure)
{
    float3 color = vfx::wetColor(recolored, sea, exposure);
    if (!glows)
        return color;
    float emission = (glow * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
    return (scene::emissionScale() * emission) * color + color;
}
} // namespace diablo4::custom

/// `invasionPortal_primary_V01`: the gradient along the energy (warped by a twentieth of the
/// warp map), by the mask cubed and the shape's inverse squared, thirtyfold; whole alpha, so
/// Helltide's water wholly darkened; the glow the energy's.
public struct VfxCustomInvasionPortal : IVfxCustomBody
{
    static float energy(VfxCustomUvs uv)
    {
        float warp = sampleMap(vfx::customWarpMap, uv.pair1).x * 0.05; // formula
        return 1.0 - sampleMap(vfx::customEnergyMap, uv.pair0 + warp).x;
    }
    public static float3 color(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        float inverse = 1.0 - sampleMap(vfx::customShapeMap, uv.pair2).x;
        float k = (powExp2(sampleMap(vfx::customMaskMap, uv.pair3).x, 3.0) * (inverse * inverse)) * 30.0; // formula
        return k * custom::gradient(energy(uv), values);
    }
    public static float shaped(Interpolants i, VfxCustomUvs uv, float3 values) { return 1.0; }
    public static float glow(Interpolants i, VfxCustomUvs uv, float3 values) { return energy(uv); }
    public override static float3 sea(float shaped) { return scene::helltideWaterColor() * custom::kWaterKept; }
};

/// `PvP_invasionPortal_flatCircle`: a deep red by the shape; the alpha the shape doubled,
/// raised by the vertex's amount, fivefold, by the mask and the cut's inverse; glowing so.
public struct VfxCustomInvasionCircle : IVfxCustomBody
{
    public static float3 color(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        float shape = sampleMap(vfx::customShapeMap, uv.pair2).x;
        return float3(shape * 0.106156, shape * 0.000175, shape * 0.000175); // formula
    }
    public static float shaped(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        float shape = sampleMap(vfx::customShapeMap, uv.pair2).x;
        float power = VfxLayout.dissolveAmount(i) * 3.0 + 1.0; // formula
        return (saturate(powExp2(shape * 2.0, power) * 5.0) * sampleMap(vfx::customMaskMap, uv.pair0).x) * // formula
               (1.0 - sampleMap(vfx::customCutMap, uv.pair1).x);
    }
    public static float glow(Interpolants i, VfxCustomUvs uv, float3 values) { return shaped(i, uv, values); }
};

/// `treasuregoblin_portal_fail_flatCircle`: two golds by the shape doubled; the alpha the shape
/// raised by the vertex's amount (the glow), by the mask and the cut's inverse (mirrored).
public struct VfxCustomFailCircle : IVfxCustomBody
{
    static float raised(Interpolants i, VfxCustomUvs uv)
    {
        float power = VfxLayout.dissolveAmount(i) * 2.0 + 1.0;
        return saturate(powExp2(sampleMap(vfx::customShapeMap, uv.pair2).x, power));
    }
    public static float3 color(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        float s = saturate(sampleMap(vfx::customShapeMap, uv.pair2).x * 2.0);
        return s * float3(0.124862015, 0.557758987, 0.227561012) + float3(0.875137985, 0.246800005, 0.0356139988); // formula
    }
    public static float shaped(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        return (raised(i, uv) * sampleMap(vfx::customMaskMap, uv.pair0).x) * (1.0 - sampleMap(vfx::customCutMap, -uv.pair1).x);
    }
    public static float glow(Interpolants i, VfxCustomUvs uv, float3 values) { return raised(i, uv); }
};

/// `treasuregoblin_portal_shader_infusion`: two golds by the shape raised by the vertex's amount
/// (5 down to 1); the alpha and glow that by the mask.
public struct VfxCustomInfusion : IVfxCustomBody
{
    static float raised(Interpolants i, VfxCustomUvs uv)
    {
        float power = 5.0 - VfxLayout.dissolveAmount(i) * 4.0; // formula
        return powExp2(sampleMap(vfx::customShapeMap, uv.pair1).x, power);
    }
    public static float3 color(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        return raised(i, uv) * float3(0.100615025, 0.403142989, 0.363783002) + float3(0.899384975, 0.554226995, 0.215764001); // formula
    }
    public static float shaped(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        return sampleMap(vfx::customMaskMap, uv.pair0).x * raised(i, uv);
    }
    public static float glow(Interpolants i, VfxCustomUvs uv, float3 values) { return shaped(i, uv, values); }
};

/// `treasuregoblin_portal_line_energy`: two golds by the energy raised by the vertex's amount;
/// the alpha and glow the mask (its pair turned), the cut (u up v, v down u), the shape and
/// the energy, each sharpened.
public struct VfxCustomLineEnergy : IVfxCustomBody
{
    static float raised(Interpolants i, VfxCustomUvs uv)
    {
        float power = VfxLayout.dissolveAmount(i) * 2.0 + 1.0;
        return powExp2(sampleMap(vfx::customEnergyMap, uv.pair1).x, power);
    }
    public static float3 color(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        return raised(i, uv) * float3(0.387934029, 0.571091056, 0.0587419979) + float3(0.612065971, 0.173438996, 0.0399469994); // formula
    }
    public static float shaped(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        float mask = saturate(powExp2(sampleMap(vfx::customMaskMap, uv.pair3.yx).x, 1.0) * 3.0); // formula
        float cut = saturate(powExp2(sampleMap(vfx::customCutMap, float2(uv.pair0.y, 1.0 - uv.pair0.x)).x, 1.0));
        return ((mask * cut) * saturate(sampleMap(vfx::customShapeMap, uv.pair2).x * 5.0)) * saturate(raised(i, uv) * 3.0); // formula
    }
    public static float glow(Interpolants i, VfxCustomUvs uv, float3 values) { return shaped(i, uv, values); }
};

/// `treasuregoblin_fail_aethereal_meshes`: the gradient along the energy; the glow the energy
/// raised by the vertex's amount, the alpha that by the shape and the mask (pair 2 turned).
public struct VfxCustomAethereal : IVfxCustomBody
{
    public static float3 color(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        return custom::gradient(sampleMap(vfx::customEnergyMap, uv.pair0).x, values);
    }
    public static float glow(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        float power = VfxLayout.dissolveAmount(i) * 3.0 + 1.0; // formula
        return saturate(powExp2(sampleMap(vfx::customEnergyMap, uv.pair0).x, power));
    }
    public static float shaped(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        float shape = saturate(powExp2(sampleMap(vfx::customShapeMap, uv.pair1).x, 3.0) * 2.0); // formula
        float mask = saturate(powExp2(sampleMap(vfx::customMaskMap, uv.pair2.yx).x, 1.0) * 2.0);
        return (shape * mask) * glow(i, uv, values);
    }
};

/// `treasuregoblin_portal_mesh_ring`: the occlusion's inverse (the ring) and the mask; the
/// gradient along them; the glow the ring tenfold by the mask raised by the actor's distortion
/// value (3 down to 1), plus its sharp core; the alpha that by the rim's inverse and the glow's
/// first part.
public struct VfxCustomMeshRing : IVfxCustomBody
{
    static float ring(VfxCustomUvs uv) { return 1.0 - sampleMapWith(ao, rampSampler, uv.pair0).x; }
    static float core(VfxCustomUvs uv) { return saturate(powExp2(ring(uv), 6.0) * 15.0); } // formula
    static float band(VfxCustomUvs uv, float3 values)
    {
        float power = 3.0 - values.y * 2.0; // formula
        return (powExp2(ring(uv), 1.0) * 10.0) * powExp2(sampleMap(vfx::customMaskMap, uv.pair7).x, power); // formula
    }
    public static float3 color(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        float mask = sampleMap(vfx::customMaskMap, uv.pair7).x;
        return custom::gradient(saturate(((mask + core(uv)) * 3.0) * powExp2(ring(uv), 1.0)), values); // formula
    }
    public static float glow(Interpolants i, VfxCustomUvs uv, float3 values) { return band(uv, values) + core(uv); }
    public static float shaped(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        return ((1.0 - saturate(powExp2(vfxRopeFacing(i), 1.0))) * band(uv, values)) * glow(i, uv, values);
    }
};

/// `PvP_invasionPortal_ring_V01`: the shape (through the ramp's sampler) by the mask cubed,
/// the noise tenfold and the cut (raised by 0.65 of v) squared; the gradient along it, the
/// alpha it; no glow.
public struct VfxCustomInvasionRing : IVfxCustomBody
{
    public static float3 color(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        return custom::gradient(shaped(i, uv, values), values);
    }
    public static float shaped(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        float cut = sampleMap(vfx::customCutMap, float2(uv.pair0.x, uv.pair0.y + 0.65)).x; // formula
        float mask = saturate(powExp2(sampleMap(vfx::customMaskMap, uv.pair3).x, 3.0) * 3.0); // formula
        float noise = saturate(powExp2(sampleMap(vfx::customNoiseMap, uv.pair1).x, 1.0) * 10.0); // formula
        return powExp2(sampleMapWith(vfx::customShapeMap, rampSampler, uv.pair2).x, 1.0) * ((mask + noise) + cut * cut);
    }
    public override static bool glows() { return false; }
    public static float glow(Interpolants i, VfxCustomUvs uv, float3 values) { return 0.0; }
};

/// `treasuregoblin_twistedSphere_closingFlare`: two golds down the mesh's v; the alpha the shape
/// fifty-thousandfold; no glow.
public struct VfxCustomClosingFlare : IVfxCustomBody
{
    public static float3 color(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        return powExp2(uv.uv0.y, 1.0) * float3(0.333851039, 0.306627035, 0.0453849994) + float3(0.51740098, 0.186988994, 0.0370290019); // formula
    }
    public static float shaped(Interpolants i, VfxCustomUvs uv, float3 values)
    {
        return sampleMap(vfx::customShapeMap, uv.pair0).x * 50000.0; // formula
    }
    public override static bool glows() { return false; }
    public static float glow(Interpolants i, VfxCustomUvs uv, float3 values) { return 0.0; }
};

/// A portal surface of its own, body @p B, on the skinned actor.
public struct VfxActorCustom<B : IVfxCustomBody> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxCustomUvs uv = VfxCustomUvs(i);
        float3 values = VfxActorSkinned.values(i);
        float3 color = B.color(i, uv, values);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float shaped = B.shaped(i, uv, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        float3 lit = custom::lit(recolored, B.sea(shaped), values.x * B.glow(i, uv, values), B.glows(), exposure);
        return float4(VfxBlendFogPlain.apply(i, lit), alpha);
    }
};
