// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The flipbook blend's model surfaces (V5 round 3, fork G): `actor_blend_flipbookBlend_unlit`
// and its forms. The flipbook particle's shape (graphs/vfx/particle_flipbook.slang) on an
// effect actor: one frame of the flipbook blended into the next by the actor's clock, the
// uber's recolour with its hue shift, and V3's soft alpha, colour and fog
// (nodes/vfx/actor_blend.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_flipbook";

// The vertex program writes the step to the next frame's UV in TEXCOORD8.xy and packs the UV
// pairs after it, two to a TEXCOORD. The particle's policies read pairs counted from TEXCOORD7,
// so the first (TEXCOORD9.xy) is their pair 4 (D4_VFX_PAIR_<name>, tools/d4_shaders_cfg.py).

/// Where the actor's flipbook keeps its frame.
public struct VfxActorFlipbookLayout
{
    /// How far the actor's frame has gone toward the next: its fraction.
    [ForceInline] public static float blend(Interpolants i) { return frac(actor::flipbookFrame()); }
    /// The step from the frame's UV to the next frame's.
    [ForceInline] public static float2 frameStep(Interpolants i) { return i.texcoord8().xy; }
};

/// The actor's dissolve (`94`): the particle's on the vertex's amount (VfxLayout).
public struct VfxActorFlipbookDissolve : IVfxParticleDissolve
{
    public static float keep<D : IVfxParticleDistortion>(Interpolants i, float2 offset, float gap)
    {
        float2 uv = D.move(vfxParticlePair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float value = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, uv).x;
        return vfx::uberDissolve(forward::uberDissolveAmount(VfxLayout.dissolveAmount(i), gap), value);
    }
    public static float gradientU(float shaped, float dyeT) { return VfxParticleDissolveOn.gradientU(shaped, dyeT); }
};

/// The flipbook's shape: its frame (the shape's pair) toward the next by the blend, both moved
/// by the distortion over a frame's span (draw::flipbookFrameSize).
float vfxActorFlipbookShape<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
{
    float2 frameOffset = offset * draw::flipbookFrameSize();
    float strength = mat(UVDistortionShapeStrength);
    float2 uv = vfxParticlePair(i, D4_VFX_PAIR_shape);
    float next = sampleMapWith(vfx::shapeMap, vfxShapeSampler, D.move(VfxActorFlipbookLayout.frameStep(i) + uv, frameOffset,
                                                                       strength)).x;
    float now = sampleMapWith(vfx::shapeMap, vfxShapeSampler, D.move(uv, frameOffset, strength)).x;
    return (next - now) * VfxActorFlipbookLayout.blend(i) + now;
}

/// What a form takes from the flipbook's shape for its alpha, and the colour it lays over the
/// scene from the recoloured @p recolored, the alpha @p alpha, the glow @p glow and the
/// view's @p exposure.
public interface IVfxActorFlipbookForm
{
    static float alpha1(float shape);
    static float3 color(float3 recolored, float alpha, float glow, float exposure);
}

/// The shape itself, and V3's forward colour (vfxBlendColor).
public struct VfxActorFlipbookPlain : IVfxActorFlipbookForm
{
    public static float alpha1(float shape) { return shape; }
    public static float3 color(float3 recolored, float alpha, float glow, float exposure)
    {
        return vfxBlendColor(recolored, alpha, glow, exposure);
    }
};

/// `_Max_de_jour`: the shape raised to Alpha Power by Alpha Multipler; V3's colour with its hue,
/// saturation and value moved by HSV Hue Shift, Saturation and Value before the glow.
public struct VfxActorFlipbookGraded : IVfxActorFlipbookForm
{
    public static float alpha1(float shape) { return saturate(powExp2(shape, mat(AlphaPower)) * mat(AlphaMultipler)); }
    public static float3 color(float3 recolored, float alpha, float glow, float exposure)
    {
        float3 albedo = vfxHostileTint(recolored);
        float3 tone = matOn(ExposureCompensationEnabled) ? albedo / exposure : albedo;
        float3 sea = scene::helltideWaterColor();
        float3 water = (((sea * vfx::kWaterDarken) * alpha + sea) - tone) * vfxWet() + tone;
        tone = matOn(RecolorForHelltideWater) ? water : tone;
        float3 hsv = rgbToHsv(tone);
        float3 graded = hsvToRgb(float3(frac(mat(HSVHueShift) + hsv.x), saturate(mat(HSVSaturation) + hsv.y),
                                        saturate(hsv.z + mat(HSVValue))));
        float emission = (glow * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
        // The game's fast math took red's glow apart from green's and blue's.
        float2 greenBlue = (scene::emissionScale() * emission) * graded.yz + graded.yz;
        return float3((graded.x * emission) * scene::emissionScale() + graded.x, greenBlue);
    }
};

/// The colour map's colour where the flipbook reads it: along the gradient by the shaped alpha
/// @p shaped toward the dyed @p dyeT, or at the colour's pair moved by the distortion; by the
/// vertex's colour where Use Vertex Color, then the global tint.
float4 vfxActorFlipbookColor<D : IVfxParticleDistortion, X : IVfxParticleDissolve>(Interpolants i, float2 offset, float shaped,
                                                                                   float dyeT)
{
    float2 mapUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
    float2 uv = vfx::uberColorUv(X.gradientU(shaped, dyeT), actor::vfxValues().z, mapUv);
    float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv);
    float3 tinted = (matOn(UseVertexColor) ? color.xyz * i.color0().xyz : color.xyz) * mat(ColorGlobalTint).xyz;
    return float4(tinted, color.w);
}

/// The unlit flipbook blend: the flipbook particle's shape, noises (N) and dissolve (X) under
/// the distortion D, its colour recoloured as the skinned uber's (vfxRecolor), glowing by the
/// actor's emissive value, with V3's forward alpha, the form P's alpha and colour, under the
/// fog F.
public struct VfxActorFlipbookForward<D : IVfxParticleDistortion, N : IVfxParticleNoise, X : IVfxParticleDissolve,
                                      P : IVfxActorFlipbookForm, F : IVfxBlendFog> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 noise = N.sample<D>(i, offset);
        float alpha1 = P.alpha1(vfxActorFlipbookShape<D>(i, offset));

        float keep = X.keep<D>(i, offset, gap);
        float shaped = N.shaped(alpha1, noise);
        float4 color = vfxActorFlipbookColor<D, X>(i, offset, shaped, shaped * keep);
        float alpha = (N.alphaShape(alpha1, noise) * color.w) * keep;
        float exposure = viewExposure();
        float3 lit = P.color(vfxRecolor<VfxActorSkinned>(color.xyz), alpha, actor::vfxValues().x, exposure);
        return float4(F.apply(i, lit), vfxBlendAlpha(i, alpha, gap, exposure));
    }
};

/// What shadows a simply lit effect actor (the lit flipbooks, the fog actors).
interface IVfxSimpleShadows
{
    static pixellight::Shadows shadows(float3 P);
}

/// `_environment_noShadow`, `_noShadows`: no shadow maps.
public struct VfxSimpleShadowsNone : IVfxSimpleShadows
{
    static pixellight::Shadows shadows(float3 P) { return simplelight::unshadowed(); }
};

/// The simple light's shadows, with the per-pixel light's cube bias.
public struct VfxSimpleShadowsFine : IVfxSimpleShadows
{
    static pixellight::Shadows shadows(float3 P) { return simplelight::shadowsFine(P); }
};

/// The lit flipbook blend (`actor_blend_flipbookBlend_lit` and its `_environment_noShadow`): the
/// unlit's shape, noises (N), dissolve (X) and colour under the distortion D, toward Helltide's
/// water as the translucent uber's, lit as a dielectric on the vertex's normal under the
/// shadows L with the light through it tinted by Particle Translucency Color; then the fog
/// volumes.
public struct VfxActorFlipbookLit<D : IVfxParticleDistortion, N : IVfxParticleNoise, X : IVfxParticleDissolve,
                                  L : IVfxSimpleShadows> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 noise = N.sample<D>(i, offset);
        float alpha1 = vfxActorFlipbookShape<D>(i, offset);

        float keep = X.keep<D>(i, offset, gap);
        float shaped = N.shaped(alpha1, noise);
        float4 color = vfxActorFlipbookColor<D, X>(i, offset, shaped, shaped * keep);
        float alpha = (N.alphaShape(alpha1, noise) * color.w) * keep;
        float exposure = viewExposure();

        float glow = actor::vfxValues().x * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glow / exposure : glow) * mat(RemotePlayerAlphaFadeValue);
        float3 tinted = vfxHostileTint(vfxRecolor<VfxActorSkinned>(color.xyz));
        float3 sea = scene::helltideWaterColor();
        float3 wetColor = matOn(RecolorForHelltideWater) ? ((sea - tinted) + (sea * vfx::kWaterDarken) * alpha) * vfxWet() + tinted
                                                         : tinted;
        float4 through = mat(ParticleTranslucencyColor);

        float3 P = i.viewPosition();
        float3 lit = simplelight::shadeTranslucentDielectric(P, normalize(i.viewNormal()), saturate(wetColor), emission,
                                                             saturate((through.w * through.xyz) * wetColor), L.shadows(P));
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      vfxBlendAlpha(i, alpha, gap, exposure));
    }
};
