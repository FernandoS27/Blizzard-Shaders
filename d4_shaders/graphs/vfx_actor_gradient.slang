// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_gBuffer_uber_lit_pbr_colorGradient_pbrTex_vertexAnim` (P31), on
// graphs/vfx_actor.slang's nodes: the colour read along its gradient (89), with
// no colour mask, and the colour map laid over it by the vertex fresnel.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_VFX_PAIR_normal
#define D4_VFX_PAIR_normal 0
#endif
#ifndef D4_VFX_PAIR_noise1
#define D4_VFX_PAIR_noise1 0
#endif
#ifndef D4_VFX_PAIR_color
#define D4_VFX_PAIR_color 0
#endif
#ifndef D4_VFX_PAIR_shape
#define D4_VFX_PAIR_shape 0
#endif
#ifndef D4_VFX_PAIR_shapeAlt
#define D4_VFX_PAIR_shapeAlt 0
#endif
#ifndef D4_VFX_PAIR_dissolve
#define D4_VFX_PAIR_dissolve 0
#endif
#ifndef D4_VFX_FRESNEL
#define D4_VFX_FRESNEL 14
#endif

/// vfxShape without the colour mask: the gradient's V is the actor's own. @p shaped
/// is the shape's noise before the dissolve, which masks the glow.
VfxShape vfxShapeUnmasked<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset,
                                                            out float shaped)
{
    float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float dissolveMap = sampleMapWith(tex94, vfxNoiseSampler, dissolveUv).x;
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(tex97, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
    shapeUv = D.move(shapeUv, offset, mat(UVDistortionShapeStrength));
    v.shape = tex12.SampleBias(vfxShapeSampler, shapeUv, gStatic[107].w - 2.0).x;
    portableClip(v.shape - kShapeCutoff);

    v.dissolve = vfxDissolve(i, dissolveMap);
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        1.0 - mat(ColorGradientV) * values.z);
    return v;
}

/// The vertex fresnel lays the colour map over the gradient's colour (x, where
/// Fresnel Toggle says), drives the emissive (y) and the alpha (z); Mask
/// Emissive By Alpha dims the glow by the shape's noise. The normal's intensity
/// and Helltide's water as VfxActorUberAnim's.
public struct VfxActorUberGradientAnim<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, P : IVfxPbrSource> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float shaped;
        VfxShape v = vfxShapeUnmasked<N, D>(i, values, offset, shaped);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float glow = vfxGlow(vfxEmissiveMask(i, values), vertexFresnel.y);
        glow = (saturate(shaped) * glow - glow) * mat(MaskEmissiveByAlpha) + glow;

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        float3 gradientColor = sampleMapWith(tex89, vfxShapeSampler, v.gradient).xyz;
        float3 color = (sampleMapWith(tex11, vfxNoiseSampler, colorUv).xyz - gradientColor) *
                           (mat(FresnelToggle) > 0.5 ? vertexFresnel.x : 1.0) +
                       gradientColor;
        color = mat(UseVertexColor) > 0.5 ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float fresnelAlpha = mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : vertexFresnel.z;
        float alpha = saturate(((saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve) *
                                fresnelAlpha) * mat(AlphaBrightnessGlobal));
        float threshold = ditherThreshold(i.position().xy);
        float glowExposed = mat(EmissiveMultiplier) * glow;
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
