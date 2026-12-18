// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_blend_uber_lit_pbr` and its forms (V5 round 3, fork A): the forward VFX uber of
// graphs/vfx/actor_blend.slang (its shape, colour, recolour and alpha) lit per pixel as the lit
// trail is (nodes/vfx/pixel_lighting.slang): the recoloured colour, toward Helltide's water, is
// the albedo, its glow the emission, the normal map on the mesh's tangent frame turned on a
// two-sided draw's back face, Metalness and Roughness; then the fog volumes. Its root is
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_forms";
__include "graphs/vfx/particle_variants";

/// How a lit form turns its normal on a back face: where the draw is two-sided (CBAppearance's
/// flag).
public interface IVfxLitFacing
{
    static float3 turn(float3 normal, Interpolants i);
}

public struct VfxLitFacingTwoSided : IVfxLitFacing
{
    public static float3 turn(float3 normal, Interpolants i)
    {
        return i.isFrontFace() || (appearance::flags() & appearance::kTwoSided) == 0u ? normal : -normal;
    }
};

/// `_twoSided`: on every back face.
public struct VfxLitFacingAlways : IVfxLitFacing
{
    public static float3 turn(float3 normal, Interpolants i) { return i.isFrontFace() ? normal : -normal; }
};

/// The forms that never turn it.
public struct VfxLitFacingNone : IVfxLitFacing
{
    public static float3 turn(float3 normal, Interpolants i) { return normal; }
};

/// The plain forms' roughness and metal: Roughness and Metalness (`_pbrTex` maps them,
/// VfxPbrMapped; `_vertexAnim` takes MultiMat Metallic 00, VfxPbrConstant).
public struct VfxPbrMaterial : IVfxPbrSource
{
    public static float roughness(Interpolants i) { return mat(Roughness); }
    public static float metal(Interpolants i) { return mat(Metalness); }
};

/// What a lit form lays along the shape's alpha (the alpha after the vertex fresnel).
public interface IVfxBlendLitForm
{
    /// The edge (u, weight) the alpha @p shaped burns along; none by default.
    static float2 edge(float shaped) { return float2(0.0, 0.0); }
    /// The colour, before the vertex's, toward the edge's.
    static float3 color(float3 color, float2 edge) { return color; }
    /// The alpha the alpha and Helltide's water read.
    static float shaped(Interpolants i, float shaped, float2 edge) { return shaped; }
    static float glow(float glow, float2 edge) { return glow; }
    /// The glow of the emissive mask (by the actor's @p values) by vertex fresnel @p fresnel, by
    /// the switches.
    static float glowOf(Interpolants i, float3 values, float fresnel) { return vfxGlow(vfxEmissiveMask(i, values), fresnel); }
    /// Whether the distortion moves the normal map's set too.
    static bool movesNormal() { return true; }
    /// The dissolve the alpha takes, the shape's @p dissolve by default; the map read at
    /// @p dissolveUv, the forward softness @p softness.
    static float dissolve(Interpolants i, float2 dissolveUv, float softness, float dissolve) { return dissolve; }
    /// The alpha written, out of the faded @p alpha.
    static float alpha(Interpolants i, float alpha) { return alpha; }
    /// Whether the shape node is vfxBlendShapeMasked (else vfxBlendShape).
    static bool maskedShape() { return false; }
    /// Where vfxBlendShapeMasked reads noise 1, before the distortion.
    static float2 noiseSet(Interpolants i) { return vfxPair(i, D4_VFX_PAIR_noise1); }
    /// Where the normal map is read, before the distortion.
    static float2 normalSet(Interpolants i) { return vfxPair(i, D4_VFX_PAIR_normal); }
    /// The pixel lit, with @p emission (pixellight::shade's lights).
    static float3 shade(pixellight::Pixel px, float3 emission) { return pixellight::shade(px, emission, vfxNoiseSampler); }
}

public struct VfxBlendLitPlain : IVfxBlendLitForm
{
};

/// `vfx_actor_blend_unique_waterfall`: the vertex alpha in the alpha's dissolve amount too, and
/// the alpha dithered to 0 or 1 where Use Dithered Alpha is on.
public struct VfxBlendLitWaterfall : IVfxBlendLitForm
{
    public override static float dissolve(Interpolants i, float2 dissolveUv, float softness, float dissolve)
    {
        float amount = ((VfxLayout.dissolveAmount(i) * i.color0().w) * mat(AlphaDissolve)) * softness;
        return vfx::uberDissolve(amount, sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x);
    }
    public override static float alpha(Interpolants i, float alpha)
    {
        return matOn(UseDitheredAlpha) ? (alpha >= ditherThreshold(i.position().xy) ? 1.0 : 0.0) : alpha;
    }
};

/// `vfx_actor_unique_blend_pbr_lit_vertexAnim_clampNoise_emissiveFresnel`: the glow always the
/// mask by the vertex fresnel (plus Fresnel Add Emissive); the normal's set unmoved.
public struct VfxBlendLitEmissiveFresnel : IVfxBlendLitForm
{
    public override static float glowOf(Interpolants i, float3 values, float fresnel)
    {
        return (mat(FresnelAddEmissive) + fresnel) * vfxEmissiveMask(i, values);
    }
    public override static bool movesNormal() { return false; }
};

/// `vfx_actor_unique_townPortal_windMesh`: the normal's set unmoved.
public struct VfxBlendLitUnmovedNormal : IVfxBlendLitForm
{
    public override static bool movesNormal() { return false; }
};

/// `_clampNoise_emissiveFresnel`'s vertex fresnel: its alpha (x) always, its emissive (y); the
/// roughness and metal of VfxPbrConstant.
public struct VfxFormFresnelAlpha : IVfxTestedForm
{
    public static float fresnelAlpha(float4 fresnel) { return fresnel.x; }
    public static float roughness(Interpolants i) { return VfxPbrConstant.roughness(i); }
    public static float metal(Interpolants i) { return VfxPbrConstant.metal(i); }
};

/// `_dissolveEdge`: the burning edge of graphs/vfx/actor_forms.slang; its colour read along its
/// gradient (90), its glow winning where brighter, its u added to the alpha.
public struct VfxBlendLitDissolveEdge : IVfxBlendLitForm
{
    public override static float2 edge(float shaped) { return vfxDissolveEdge(shaped); }
    public override static float3 color(float3 color, float2 edge)
    {
        float3 edgeColor = sampleMapWith(vfx::edgeGradientMap, rampSampler, float2(edge.x, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        return (edgeColor - color) * edge.y + color;
    }
    public override static float shaped(Interpolants i, float shaped, float2 edge) { return edge.x + shaped; }
    public override static float glow(float glow, float2 edge) { return max(mat(AlphaDissolveEdgeEmissiveMultiplier) * edge.y, glow); }
};

/// `_nearMask`: the alpha faded out toward the camera (Near Mask Min, Max).
public struct VfxBlendLitNearMask : IVfxBlendLitForm
{
    public override static float shaped(Interpolants i, float shaped, float2 edge) { return shaped * vfxParticleNearMask(i); }
};

/// vfxBlendShape whose gradient takes the shape by the noise (no Shape Mask Color Gradient
/// Influence), noise 1 read at @p noiseSet.
VfxShape vfxBlendShapeMasked<N : IVfxNoise, D : IVfxDistortion>(Interpolants i, float3 values, float2 offset, float softness,
                                                                float2 noiseSet)
{
    float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
    float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
    float2 noise1Uv = D.move(noiseSet, offset, mat(UVDistortionNoise1Strength));
    VfxShape v;
    v.noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x;
    v.noise2 = N.second<D>(i, offset);
    float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
    shapeUv = D.move(shapeUv, offset, mat(UVDistortionShapeStrength));
    v.shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
    portableClip(v.shape - kShapeCutoff);

    v.dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * softness, dissolveMap);
    float shaped = saturate((N.shape(v.noise1, v.noise2) * v.shape) * mat(AlphaShapeNoiseMultiplier));
    float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    float under = 1.0 - mat(ColorGradientV) * values.z;
    v.gradient = float2((shaped * v.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped,
                        (colorMask - under) * mat(ColorMaskAmountOnGradientV) + under);
    return v;
}

/// `mm_vfx_actor_blend_alphaSwipe_uber_lit_pbr_vertexAnim_skinEnabled`: the alpha by the swipe
/// map (`16`) offset by the actor's swipe (values' y, -1..1), smoothstepped between Alpha Swipe
/// Falloff Min and Max (VfxParticleSwipeMapped's). Its glow is the mask map's alone (not by the
/// actor's value): by the vertex fresnel plus Fresnel Add Emissive, or with no fresnel whole
/// unless the blend adds.
public struct VfxBlendLitAlphaSwipe : IVfxBlendLitForm
{
    public override static float glowOf(Interpolants i, float3 values, float fresnel)
    {
        float plain = mat(FresnelEmissiveBlendMode) == FresnelBlend.Add ? 0.0 : 1.0;
        return sampleMap(emissiveMaskMap, vfxPair(i, D4_VFX_PAIR_mask)).x *
               (mat(ZSwitchActorFresnelEmissiveMethod) == FresnelMethod.None ? plain : mat(FresnelAddEmissive) + fresnel);
    }
    public override static float shaped(Interpolants i, float shaped, float2 edge)
    {
        float swipe = saturate(toSigned(VfxActorSkinned.values(i).y) + sampleMap(vfx::alphaSwipeMap, vfxPair(i, D4_VFX_PAIR_swipe)).x);
        float t = saturate((swipe - mat(AlphaSwipeFalloffMin)) / (mat(AlphaSwipeFalloffMax) - mat(AlphaSwipeFalloffMin)));
        return shaped * saturate(smoothCurve(t));
    }
};

/// `_vertexAnim_noUVDist`: vfxBlendShapeMasked's shape; the unshadowed spots' projected
/// textures in the light (nodes/vfx/pixel_lighting_cookies.slang).
public struct VfxBlendLitNoUvDist : IVfxBlendLitForm
{
    public override static bool maskedShape() { return true; }
    public override static float3 shade(pixellight::Pixel px, float3 emission)
    {
        return cookielight::shade(px, emission, vfxNoiseSampler);
    }
};

/// `DEPRECATED_..._cylindricalUV`'s object point (TEXCOORD7), whose bounds' cylinder its noises
/// are read around.
public struct VfxCylinderLayout
{
    public static float4 objectPosition(Interpolants i) { return i.texcoord(7); }
};

/// The cylindrical forms' noise: 1 and 2 around the bounds' cylinder (actor::boundsCylinderUv),
/// multiplied by Alpha Noise Multiplier alone.
public struct VfxNoiseCylinder : IVfxNoise
{
    public static float second<D : IVfxDistortion>(Interpolants i, float2 offset)
    {
        float2 around = actor::boundsCylinderUv(VfxCylinderLayout.objectPosition(i));
        return sample(D.move(around, offset, mat(UVDistortionNoise2Strength)));
    }
    public static float sample(float2 uv) { return VfxNoiseTwo.sample(uv); }
    public static float shape(float first, float second) { return saturate((second * mat(AlphaNoiseMultiplier)) * first); }
    public static float alpha(float first, float second) { return shape(first, second); }
};

/// What the cylindrical form's normal map is read at: the cylinder of a point its program never
/// sets, NaN in the game's [inferred: the vertex program writes no normal set].
static const float kUnsetLane = asfloat(0x7FC00000u);

/// `DEPRECATED_vfx_actor_transparent_uber_pbr_skinEnabled_lit_cylindricalUV`: the noises
/// around the bounds' cylinder (VfxNoiseCylinder) in vfxBlendShapeMasked; the normal map read
/// at kUnsetLane's cylinder, unmoved.
public struct VfxBlendLitCylinder : IVfxBlendLitForm
{
    public override static bool maskedShape() { return true; }
    public override static float2 noiseSet(Interpolants i)
    {
        return actor::boundsCylinderUv(VfxCylinderLayout.objectPosition(i));
    }
    public override static float2 normalSet(Interpolants i)
    {
        return actor::boundsCylinderUv(float4(kUnsetLane, kUnsetLane, kUnsetLane, 1.0));
    }
    public override static bool movesNormal() { return false; }
};

/// The lit forms' tail: the hostile tint of the colour @p recolored toward Helltide's water
/// (darkened by the alpha @p shaped) is the albedo, the roughness @p roughness (toward 0.1 in
/// the water) and metal @p metal; the tangent-space @p normal at Normal Intensity, turned by
/// @p F; lit by @p L with the emission of @p glow, then fogged with the volumes. Alpha @p alpha.
float4 vfxBlendLit<F : IVfxLitFacing, L : IVfxBlendLitForm>(Interpolants i, float3 recolored, float shaped, float glow,
                                                             float exposure, float alpha, float3 normal, float roughness,
                                                             float metal)
{
    float glowExposed = glow * mat(EmissiveMultiplier);
    float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                     mat(RemotePlayerAlphaFadeValue);
    float wet = vfxWet();
    bool water = matOn(RecolorForHelltideWater);
    float3 tinted = vfxHostileTint(recolored);
    float3 sea = scene::helltideWaterColor();
    float3 albedo = saturate(water ? ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * wet + tinted : tinted);
    float wetRoughness = saturate(water ? wet * (vfx::kWaterRoughness - shaped) + shaped : roughness);

    float3 n = vfxNormalIntensity(normal);
    float3 P = i.viewPosition();
    pixellight::Pixel px = pixellight::pixel(P, F.turn(normalize(tangentToView(n, i)), i), normalize(-P), albedo,
                                             saturate(metal), wetRoughness);
    float3 lit = L.shade(px, albedo * emission);
    // The fog volumes' far depth shares the exposure's sampler.
    return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                         exposureSampler),
                  alpha);
}

/// The lit forward uber: values @p A, noise @p N, distortion @p D, what the vertex fresnel scales
/// @p T, the roughness and metal @p M, the back face's normal @p F, the form @p L.
public struct VfxActorBlendLit<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, T : IVfxTestedForm,
                               M : IVfxPbrSource, F : IVfxLitFacing, L : IVfxBlendLitForm> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float softness = vfxBlendSoftness(gap);
        VfxShape v;
        if (L.maskedShape())
            v = vfxBlendShapeMasked<N, D>(i, values, offset, softness, L.noiseSet(i));
        else
            v = vfxBlendShape<N, D>(i, values, offset, softness);
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = T.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = L.glowOf(i, values, T.fresnelEmissive(vertexFresnel));
        float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) *
                      L.dissolve(i, dissolveUv, softness, v.dissolve);
        float2 edge = L.edge(unlit * T.fresnelAlpha(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = L.color(graded ? color : scale.y * color, edge);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float shaped = L.shaped(i, unlit * T.fresnelAlpha(vertexFresnel), edge);
        float exposure = viewExposure();
        float alpha = L.alpha(i, vfxBlendAlpha(i, shaped, gap, exposure));
        float2 normalUv = L.normalSet(i);
        normalUv = L.movesNormal() ? D.move(normalUv, offset, mat(UVDistortionNormal1Strength)) : normalUv;
        return vfxBlendLit<F, L>(i, recolored, shaped, L.glow(glow, edge), exposure, alpha,
                                 unpackNormal(sampleMap(vfx::normalMap, normalUv).xy), M.roughness(i), M.metal(i));
    }
};
