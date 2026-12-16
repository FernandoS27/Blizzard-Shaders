// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The `vfx_actor_gbuffer` uber's other forms (P30), on graphs/vfx_actor.slang's nodes:
// each spells its own tail in the game's order.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// The UV sets' places, as graphs/vfx_actor.slang takes them (a set the slot lacks reads 0).
#ifndef D4_VFX_PAIR_normal
#define D4_VFX_PAIR_normal 0
#endif
#ifndef D4_VFX_PAIR_roughness
#define D4_VFX_PAIR_roughness 0
#endif
#ifndef D4_VFX_PAIR_metal
#define D4_VFX_PAIR_metal 0
#endif
#ifndef D4_VFX_PAIR_ao
#define D4_VFX_PAIR_ao 0
#endif
#ifndef D4_VFX_PAIR_color
#define D4_VFX_PAIR_color 0
#endif
#ifndef D4_VFX_FRESNEL
#define D4_VFX_FRESNEL 14
#endif

/// The tangent-space normal scaled by Normal Intensity about +z, then normalised.
float3 vfxNormalIntensity(float3 normal)
{
    float3 m = float3(normal.x * mat(NormalIntensity), normal.y * mat(NormalIntensity), (normal.z - 1.0) * mat(NormalIntensity) + 1.0);
    return rsqrt(dot(m, m)) * m;
}

/// The dithered forms' tail (VfxActorUber's): the PBR maps, the emission and the dithered alpha.
Surface vfxPbrTexSurface<D : IVfxDistortion>(Interpolants i, float2 offset, float3 recolored, float alpha, float glow)
{
    float threshold = ditherThreshold(i.position().xy);
    float glowExposed = mat(EmissiveMultiplier) * glow;
    float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / readExposure(tex151, exposureSampler) :
                     glowExposed;

    Surface s;
    s.albedo = vfxHostileTint(recolored);
    s.roughness = sampleMap(tex112, vfxPair(i, D4_VFX_PAIR_roughness)).x;
    s.metal = sampleMap(tex116, vfxPair(i, D4_VFX_PAIR_metal)).x;
    s.ao = sampleMap(tex120, vfxPair(i, D4_VFX_PAIR_ao)).x;
    float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
    s.normal = unpackNormal(sampleMap(tex47, normalUv).xy);
    s.emission = emission * mat(RemotePlayerAlphaFadeValue);
    s.coverage = 1.0;
    s.alpha = ((i.color1().x >= threshold ? 1.0 : 0.0) * alpha) * (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
    return s;
}

/// The dissolve's burning edge, from the alpha before its brightness: the edge gradient's U
/// (x), and how much of the edge shows (y).
float2 vfxDissolveEdge(float alpha)
{
    float k = mat(AlphaDissolveEdgeSoftness) * 5.0;
    float x = powExp2(alpha * 3.1400001, mat(AlphaDissolveEdgeSoftness)) *
              (mad(k, k, 5.0) / mat(AlphaDissolveEdgeThickness)) + -1.57000005;
    float u = (((1.0 - alpha) * 0.5) * (sin(x) + 1.0)) * ceil(mad(x, -1.0, 4.71000004) * 0.00100000005);
    return float2(u, max(u, ceil(mad(x, -1.0, 1.57000005) * 0.00100000005)));
}

/// `vfx_actor_gBuffer_uber_lit_pbr_dissolveEdge`: the dithered form with a burning edge, whose
/// colour is read along its own gradient (90) and whose glow wins where brighter.
public struct VfxActorUberDissolveEdge<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxShape<N, D>(i, values, offset);
        float shaped = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float2 edge = vfxDissolveEdge(shaped);
        float2 gradient = vfxGradientClamp(v.gradient);
        float glow = max(mat(AlphaDissolveEdgeEmissiveMultiplier) * edge.y,
                         vfxGlow(vfxEmissiveMask(i, values), i.texcoord(D4_VFX_FRESNEL).x));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        colorUv = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? gradient : colorUv;
        float3 color = sampleMapWith(tex11, vfxNoiseSampler, colorUv).xyz;
        float3 edgeColor = sampleMapWith(tex90, rampSampler, float2(edge.x, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        color = (edgeColor - color) * edge.y + color;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);
        return vfxPbrTexSurface<D>(i, offset, recolored, saturate(mat(AlphaBrightnessGlobal) * (edge.x + shaped)), glow);
    }
};

/// Where a form's roughness and metal come from.
public interface IVfxPbrSource
{
    static float roughness(Interpolants i);
    static float metal(Interpolants i);
}

public struct VfxPbrMapped : IVfxPbrSource
{
    public static float roughness(Interpolants i) { return sampleMap(tex112, vfxPair(i, D4_VFX_PAIR_roughness)).x; }
    public static float metal(Interpolants i) { return sampleMap(tex116, vfxPair(i, D4_VFX_PAIR_metal)).x; }
};

public struct VfxPbrConstant : IVfxPbrSource
{
    public static float roughness(Interpolants i) { return mat(Roughness); }
    public static float metal(Interpolants i) { return mat(MultiMatMetallic00); }
};

/// The dithered `_vertexAnim` forms (`vfx_actor_gBuffer_uber_lit_pbr_[pbrTex_]vertexAnim`): the
/// vertex fresnel's emissive (x) and alpha (y), no fresnel colour, the normal's intensity and
/// Helltide's water.
public struct VfxActorUberAnim<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, P : IVfxPbrSource> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        VfxShape v = vfxShape<N, D>(i, values, offset);
        float2 gradient = vfxGradientClamp(v.gradient);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float glow = vfxGlow(vfxEmissiveMask(i, values), vertexFresnel.x);

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        colorUv = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient ? gradient : colorUv;
        float3 color = sampleMapWith(tex11, vfxNoiseSampler, colorUv).xyz;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float fresnelAlpha = mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.y;
        float alpha = saturate(((saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve) *
                                fresnelAlpha) * mat(AlphaBrightnessGlobal));
        float threshold = ditherThreshold(i.position().xy);
        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = mat(ExposureCompensationEnabled) > 0.5 ? glowExposed / readExposure(tex151, exposureSampler) :
                         glowExposed;

        Surface s;
        s.albedo = vfxWaterAlbedo(vfxHostileTint(recolored));
        s.roughness = vfxWaterRoughness(P.roughness(i));
        s.metal = P.metal(i);
        s.ao = 1.0;
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        s.normal = vfxNormalIntensity(unpackNormal(sampleMap(tex47, normalUv).xy));
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = ((i.color1().x >= threshold ? 1.0 : 0.0) * alpha) *
                  (mat(RemotePlayerAlphaFadeValue) >= threshold ? 1.0 : 0.0);
        return s;
    }
};
