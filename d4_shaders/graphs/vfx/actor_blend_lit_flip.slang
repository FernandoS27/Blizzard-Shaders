// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_blend_uber_lit_flipBlendVerticalScroll_translucent` (V5 round 5, fork T1): the lit
// forward uber (graphs/vfx/actor_blend_lit.slang) whose shape blends one flipbook frame into the
// next as the flipbook's time runs (the flipbook trail's time and start, graphs/vfx/
// trail_forms.slang), unclipped; lit with the light through it as the lit trail's is
// (pixellight::shadeTranslucent), tinted by Particle Translucency Color. Its root is
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_translucent";
__include "graphs/vfx/trail_forms";

/// The flip-blend's shape: the flipbook's frame (Flipbook Count across the shape's U, from a
/// random start where Use Random Flipbook Start is on) toward the next by the time's fraction,
/// both moved by the distortion, its U over a frame's width.
float vfxFlipBlendShape(Interpolants i, float2 offset)
{
    float t = vfx::flipbookTime();
    float frame = 1.0 / mat(FlipbookCount);
    float index = fmod(floor(t), mat(FlipbookCount));
    float start = matOn(UseRandomFlipbookStart) ? floor(mat(FlipbookCount) * VfxFlipbookLayout.random(i)) : 0.0;
    float2 uv = vfxPair(i, D4_VFX_PAIR_shape);
    float shift = (frame * offset.x) * mat(UVDistortionShapeStrength);
    float v = mat(UVDistortionShapeStrength) * offset.y + uv.y;
    float next = sampleMap(vfx::shapeMap, float2((frame * ((index + 1.0) + uv.x) + start) + shift, v)).x;
    float now = sampleMap(vfx::shapeMap, float2((frame * (index + uv.x) + start) + shift, v)).x;
    return (next - now) * fmod(t, 1.0) + now;
}

/// vfxBlendShape with the flip-blend's shape (vfxFlipBlendShape).
VfxShape vfxBlendShapeFlipBlend<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset,
                                                                   float softness)
{
    float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
    float2 noise1Uv = D.move(vfxPair(i, D4_VFX_PAIR_noise1), offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    v.shape = vfxFlipBlendShape(i, offset);

    v.dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * softness, dissolveMap);
    float shapeNoise = mat(AlphaShapeNoiseMultiplier) * N.shape(v.noise1, v.noise2);
    float shaped = saturate((v.shape * shapeNoise - shapeNoise) * mat(ShapeMaskColorGradientInfluence) + shapeNoise);
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        vfxBlendMaskedV(i, 1.0 - mat(ColorGradientV) * values.z));
    return v;
}

/// The flip-blend's shape node, with noise @p N.
public struct VfxShaperFlipBlend<N : IVfxNoise> : IVfxBlendShaper
{
    static VfxShape shape<D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness)
    {
        return vfxBlendShapeFlipBlend<N, D>(i, values, offset, softness);
    }
    static float alphaNoise(VfxShape v) { return vfxAlphaNoise<N>(v); }
};

/// vfxBlendLit's tail with the light through the pixel, tinted by Particle Translucency Color
/// (its w by its rgb) on the colour toward Helltide's water before its clamp.
float4 vfxBlendLitThrough<F : IVfxLitFacing>(Interpolants i, float3 recolored, float shaped, float glow, float exposure,
                                             float alpha, float3 normal, float roughness, float metal)
{
    float glowExposed = glow * mat(EmissiveMultiplier);
    float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                     mat(RemotePlayerAlphaFadeValue);
    float wet = vfxWet();
    bool water = matOn(RecolorForHelltideWater);
    float3 tinted = vfxHostileTint(recolored);
    float3 sea = scene::helltideWaterColor();
    float3 wetColor = water ? ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * wet + tinted : tinted;
    float3 albedo = saturate(wetColor);
    float wetRoughness = saturate(water ? wet * (vfx::kWaterRoughness - shaped) + shaped : roughness);
    float4 through = mat(ParticleTranslucencyColor);

    float3 n = vfxNormalIntensity(normal);
    float3 P = i.viewPosition();
    pixellight::Pixel px = pixellight::pixel(P, F.turn(normalize(tangentToView(n, i)), i), normalize(-P), albedo,
                                             saturate(metal), wetRoughness);
    float3 lit = pixellight::shadeTranslucent(px, albedo * emission, saturate((through.w * through.xyz) * wetColor),
                                              vfxNoiseSampler);
    // The fog volumes' far depth shares the exposure's sampler.
    return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                         exposureSampler),
                  alpha);
}

/// The lit forward uber lit through: values @p A, shape @p H, distortion @p D, what the vertex
/// fresnel scales @p T, the roughness and metal @p M, the back face's normal @p F.
public struct VfxActorBlendLitThrough<A : IVfxActor, H : IVfxBlendShaper, D : IVfxDistortion, T : IVfxTestedForm,
                                      M : IVfxPbrSource, F : IVfxLitFacing> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = H.shape<D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = vfxGlow(vfxEmissiveMask(i, values), T.fresnelEmissive(vertexFresnel));
        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * H.alphaNoise(v)) * v.dissolve;

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float shaped = unlit * T.fresnelAlpha(vertexFresnel);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        float2 normalUv = D.move(vfxPair(i, D4_VFX_PAIR_normal), offset, mat(UVDistortionNormal1Strength));
        return vfxBlendLitThrough<F>(i, recolored, shaped, glow, exposure, alpha,
                                     unpackNormal(sampleMap(vfx::normalMap, normalUv).xy), M.roughness(i), M.metal(i));
    }
};
