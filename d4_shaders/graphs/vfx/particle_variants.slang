// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit uber particle's variants (V5 round 2, fork F): `_flow`, `_fog_lit_flow` and their kin,
// the lit forward particle (graphs/vfx/particle.slang) with one more map or switch. Each keeps the
// forward particle's policies and tail where the game's float order lets it. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle";

// The UV pairs are packed two to a TEXCOORD from 7 in the order each permutation lays them
// (D4_VFX_PAIR_<name>, tools/d4_shaders_cfg.py); the values follow them (D4_VFX_FRESNEL - 1).
// None of these programs reads the vertex fresnel.

/// Where the variants keep what the forward particle's layout does not name.
public struct VfxParticleVariantLayout
{
    /// The flow morph's clock, 0..1 over the particle's life [inferred] (the values' w).
    [ForceInline] public static float morphAge(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL - 1).w; }
    /// The view position with the w the vertex wrote, as `_reactiveDistortion` takes it to the world.
    [ForceInline] public static float4 viewPoint(Interpolants i) { return i.texcoord0(); }
};

/// `_flow`'s one flow map: the UV it holds less the pair @p kBase it flows from (the distortion's
/// own, or the shape's), by the vertex's strength and U and V strengths.
public struct VfxParticleFlowOne<let kBase : int> : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i)
    {
        float2 flowed = sampleMapWith(vfx::flowUvMap1, rampSampler, vfxParticlePair(i, D4_VFX_PAIR_distortion)).xy -
                        vfxParticlePair(i, kBase);
        float strength = VfxParticleLayout.values(i).y;
        return float2((flowed.x * strength) * mat(UVDistortion1UStrength), (flowed.y * strength) * mat(UVDistortion1VStrength));
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// `_flow`'s two flow maps at the same UV, less the pair @p kBase, each by its own U and V
/// strengths, summed at half the vertex's strength.
public struct VfxParticleFlowTwo<let kBase : int> : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i)
    {
        float2 uv = vfxParticlePair(i, D4_VFX_PAIR_distortion);
        float2 base = vfxParticlePair(i, kBase);
        float2 flowed2 = sampleMapWith(vfx::flowUvMap2, rampSampler, uv).xy - base;
        float2 flowed1 = sampleMapWith(vfx::flowUvMap1, rampSampler, uv).xy - base;
        float2 sum = float2(mat(UVDistortion1UStrength) * flowed1.x + mat(UVDistortion2UStrength) * flowed2.x,
                            mat(UVDistortion1VStrength) * flowed1.y + mat(UVDistortion2VStrength) * flowed2.y);
        return (VfxParticleLayout.values(i).y * 0.5) * sum;
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// `_flow`'s flow morph: both maps read in one frame of a strip of Flow Morph Frame Count (the
/// frame by the particle's age), blended from the second's flow (by UV Distortion 1) to the
/// first's (by UV Distortion 2) on a sine of the clock, at a rate the age sets between the
/// blend times. Both flow from the pair @p kBase.
public struct VfxParticleFlowMorph<let kBase : int> : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i)
    {
        float age = VfxParticleVariantLayout.morphAge(i);
        float2 pair = vfxParticlePair(i, D4_VFX_PAIR_distortion);
        float frameWidth = 1.0 / mat(FlowMorphFrameCount);
        float frame = min(max(ceil(mat(FlowMorphFrameCount) * age) * frameWidth, 0.0), 1.0 - frameWidth);
        float2 uv = float2(frame + frameWidth * pair.x, pair.y);
        float2 base = vfxParticlePair(i, kBase);
        float2 flowed1 = sampleMapWith(vfx::flowUvMap1, rampSampler, uv).xy - base;
        float2 flowed2 = sampleMapWith(vfx::flowUvMap2, rampSampler, uv).xy - base;
        float rate = min(max(mat(FlowMorphBlendTimeMax) * age, mat(FlowMorphBlendTimeMin)), mat(FlowMorphBlendTimeMax));
        float blend = sin((scene::time() * age) * rate) * 0.5 + 0.5;
        float2 from = float2(mat(UVDistortion1UStrength) * flowed2.x, mat(UVDistortion1VStrength) * flowed2.y);
        float2 to = float2(mat(UVDistortion2UStrength) * flowed1.x, mat(UVDistortion2VStrength) * flowed1.y);
        return (blend * (to - from) + from) * VfxParticleLayout.values(i).y;
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// `_screenSpaceAvailable`'s push about the player [inferred]: how sharply it falls off from the
/// player's place on screen, and how far it moves the distortion map's UV.
static const float kPlayerPushFalloff = 5.0;
static const float kPlayerPushStrength = 0.2;

/// `_screenSpaceAvailable`'s distortion: the forward particle's map, its UV pushed along both
/// axes near the player's place on screen.
public struct VfxParticleDistortionNearPlayer : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i)
    {
        float2 toPlayer = scene::playerScreenPosition() - scene::screenFromPixel(i.position().xy);
        float near = powExp2(1.0 - sqrt(toPlayer.x * toPlayer.x + toPlayer.y * toPlayer.y), kPlayerPushFalloff);
        float push = (min(max(near, 0.0), 1.0) * kPlayerPushStrength) * near;
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_distortion) + push).xy);
        float strength = VfxParticleLayout.values(i).y;
        return float2((mat(UVDistortion1UStrength) * strength) * mapped.x, (mat(UVDistortion1VStrength) * strength) * mapped.y);
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// `_reactiveDistortion`'s screen about the player: centred on the player's place, squared to the
/// view's aspect, and scaled by Distortion 2 Mask Scale and the player's size on screen.
float2 vfxParticleAboutPlayer(Interpolants i)
{
    float2 view = appearance::viewSize();
    float2 centred = scene::screenFromPixel(i.position().xy) * 2.0 - scene::playerScreenPosition();
    float scale = 1.0 / (mat(Distortion2MaskScale) * scene::playerScreenSize());
    return float2(((view.x / view.y * 0.5) * (centred.x * 2.0 - 1.0)) * scale + 0.5, (centred.y - 0.5) * scale + 0.5);
}

/// `_reactiveDistortion`'s distortion: the first map as the forward particle reads it, and the
/// second, tiled and scrolled over the screen about the player, where the player's mask lets it
/// and fading out between UV Distortion 2's distances from the player.
public struct VfxParticleDistortionReactive : IVfxParticleDistortion
{
    public static float2 offset(Interpolants i)
    {
        float2 about = vfxParticleAboutPlayer(i);
        // The game tiles about the map's centre through a turn of zero: v's centring folds away,
        // u's survives as half the tiling added and taken back.
        float tilingU = mat(Distortion2UTiling);
        float2 scroll = float2(scene::time() * mat(UVDistortion2UScrollSpeed), scene::time() * mat(UVDistortion2VScrollSpeed));
        float2 tiled = float2(((tilingU * 0.5 + scroll.x) - tilingU * 0.5) + about.x * tilingU,
                              mat(Distortion2VTiling) * about.y + scroll.y);
        float2 second = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, tiled).xy);
        float2 first = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_distortion)).xy);
        float3 toPlayer = scene::playerPosition() - mul(scene::inverseView(), VfxParticleVariantLayout.viewPoint(i)).xyz;
        float fromPlayer = sqrt((toPlayer.x * toPlayer.x + toPlayer.y * toPlayer.y) + toPlayer.z * toPlayer.z);
        float near = smoothCurve(saturate((fromPlayer - mat(UVDistortion2DistanceMax)) /
                                          (mat(UVDistortion2DistanceMin) - mat(UVDistortion2DistanceMax))));
        float mask = sampleMapWith(vfx::playerDistortionMask, vfxShapeSampler, about).x;
        float strength = VfxParticleLayout.values(i).y;
        return float2(((mat(UVDistortion2UStrength) * second.x) * near) * mask + (first.x * strength) * mat(UVDistortion1UStrength),
                      ((mat(UVDistortion2VStrength) * second.y) * near) * mask + (first.y * strength) * mat(UVDistortion1VStrength));
    }
    public static float2 move(float2 uv, float2 offset, float strength) { return offset * strength + uv; }
};

/// Noise 1 as the forward particle reads it, the shape's alpha under it by Alpha Shape-Noise
/// Multiplier alone (`_flow`'s).
public struct VfxParticleNoiseOneScaled : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return VfxParticleNoiseOne.sample<D>(i, offset);
    }
    public static float shaped(float alpha1, float2 noise) { return saturate((mat(AlphaShapeNoiseMultiplier) * alpha1) * noise.x); }
    public static float alphaShape(float alpha1, float2 noise) { return VfxParticleNoiseOne.alphaShape(alpha1, noise); }
};

/// `_additiveNoise`'s noises: each by its Alpha Multiply, the shape under the brighter of the two.
public struct VfxParticleNoiseMax : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return VfxParticleNoiseTwo.sample<D>(i, offset) * float2(mat(Noise1AlphaMultiply), mat(Noise2AlphaMultiply));
    }
    public static float shaped(float alpha1, float2 noise)
    {
        return saturate((alpha1 * saturate(max(noise.x, noise.y))) * mat(AlphaShapeNoiseMultiplier));
    }
    public static float alphaShape(float alpha1, float2 noise)
    {
        float white = saturate(max(towardOne(noise.x, mat(Noise1AlphaLerpToWhite)), towardOne(noise.y, mat(Noise2AlphaLerpToWhite))));
        return saturate((mat(AlphaShapeNoiseMultiplier) * alpha1) * white);
    }
};

/// The baked uber's (`GENERATED_..._lit_Default_...`) noises: noise 2 by Alpha Noise Multiplier,
/// then by noise 1, the shape under them.
public struct VfxParticleNoiseProduct : IVfxParticleNoise
{
    public static float2 sample<D : IVfxParticleDistortion>(Interpolants i, float2 offset)
    {
        return VfxParticleNoiseTwo.sample<D>(i, offset);
    }
    public static float shaped(float alpha1, float2 noise)
    {
        return saturate((alpha1 * saturate((noise.y * mat(AlphaNoiseMultiplier)) * noise.x)) * mat(AlphaShapeNoiseMultiplier));
    }
    public static float alphaShape(float alpha1, float2 noise)
    {
        float white2 = towardOne(noise.y, mat(Noise2AlphaLerpToWhite));
        float white = saturate((white2 * mat(AlphaNoiseMultiplier)) * towardOne(noise.x, mat(Noise1AlphaLerpToWhite)));
        return saturate((white * alpha1) * mat(AlphaShapeNoiseMultiplier));
    }
};

/// The particle's emission before the exposure: Emissive Multiplier by the vertex's glow, or
/// (`_emissive`) the tint map's (`201`) red by it first, or (`_fakeReflection`) with the graph's
/// @p glow added.
public interface IVfxParticleEmission
{
    static float emission(Interpolants i, float glow);
}

public struct VfxParticleEmissionPlain : IVfxParticleEmission
{
    public static float emission(Interpolants i, float glow) { return mat(EmissiveMultiplier) * VfxParticleLayout.values(i).x; }
};

public struct VfxParticleEmissionReflected : IVfxParticleEmission
{
    public static float emission(Interpolants i, float glow)
    {
        return mat(EmissiveMultiplier) * (glow * mat(FakeReflectionEmissiveValue) + VfxParticleLayout.values(i).x);
    }
};

public struct VfxParticleEmissionTinted : IVfxParticleEmission
{
    public static float emission(Interpolants i, float glow)
    {
        float tint = sampleMapWith(vfx::emissiveTintMap, emissiveMaskSampler, vfxParticlePair(i, D4_VFX_PAIR_emissive)).x;
        return (tint * VfxParticleLayout.values(i).x) * mat(EmissiveMultiplier);
    }
};

/// What the light from behind adds to the light in front: nothing (the vertex passed none), or
/// through the translucency, tinted by the colour or not.
public interface IVfxParticleBackLight
{
    /// The light in front @p front and the light from behind through the colour @p rgb, before
    /// the lit particle's clamp (@p clamped).
    static float3 light(Interpolants i, float3 front, float3 rgb, bool clamped);
}

public struct VfxParticleBackNone : IVfxParticleBackLight
{
    public static float3 light(Interpolants i, float3 front, float3 rgb, bool clamped) { return front; }
};

public struct VfxParticleBackTinted : IVfxParticleBackLight
{
    public static float3 light(Interpolants i, float3 front, float3 rgb, bool clamped)
    {
        float3 translucent = rgb * mat(ParticleTranslucencyColor).xyz;
        return front + max(VfxParticleLayout.backLight(i), 0.0) * (clamped ? saturate(translucent) : translucent);
    }
};

public struct VfxParticleBackUntinted : IVfxParticleBackLight
{
    public static float3 light(Interpolants i, float3 front, float3 rgb, bool clamped)
    {
        float3 translucent = mat(ParticleTranslucencyColor).xyz;
        return front + max(VfxParticleLayout.backLight(i), 0.0) * (clamped ? saturate(translucent) : translucent);
    }
};

/// The lit particle's light (VfxParticleShadeLit) with the emission E and the light from behind B.
public struct VfxParticleShadeLitWith<E : IVfxParticleEmission, B : IVfxParticleBackLight> : IVfxParticleShade
{
    public static float3 shade(Interpolants i, float3 color, float alpha, float exposure) { return lit(i, color, alpha, exposure, 0.0); }

    /// The light with the graph's @p glow for E.
    public static float3 lit(Interpolants i, float3 color, float alpha, float exposure, float glow)
    {
        bool clamped = appearance::particleLit() > 0.5;
        float onColor = clamped ? 0.0 : 1.0;
        bool compensated = matOn(ExposureCompensationEnabled);
        float3 rgb = compensated ? (color / exposure - color) * onColor + color : color;
        rgb = vfxParticleWater(rgb, alpha);
        float emission = E.emission(i, glow);
        float unexposedEmission = emission / exposure;
        emission = compensated ? (emission - unexposedEmission) * onColor + unexposedEmission : emission;
        emission = emission * mat(RemotePlayerAlphaFadeValue);
        float3 front = (scene::emissionScale() * emission + VfxParticleLayout.vertexLight(i)) * (clamped ? saturate(rgb) : rgb);
        return forward::foggedVolume(B.light(i, front, rgb, clamped), i.fog().x, VfxParticleLayout.fogDensity(i),
                                     i.viewPosition(), VfxParticleLayout.fogVolume(i));
    }
};

/// How a variant weighs its alpha, with no fresnel: from the shape under the noise
/// @p alphaShape, the colour's @p colorAlpha and the dissolve's @p keep.
public interface IVfxParticleVariantAlpha
{
    static float alpha(Interpolants i, float alphaShape, float colorAlpha, float keep);
}

/// The forward particle's own, less its fresnel.
public struct VfxParticleAlphaPlain : IVfxParticleVariantAlpha
{
    public static float alpha(Interpolants i, float alphaShape, float colorAlpha, float keep) { return (alphaShape * colorAlpha) * keep; }
};

/// The dissolve's keep first (`_flow`, `_additiveNoise`).
public struct VfxParticleAlphaKeepFirst : IVfxParticleVariantAlpha
{
    public static float alpha(Interpolants i, float alphaShape, float colorAlpha, float keep) { return (keep * colorAlpha) * alphaShape; }
};

/// `_nearMask`'s: the dissolved alpha by Alpha Brightness, then faded in over the view depths
/// from Near Mask Min to Max.
public struct VfxParticleAlphaNearMask : IVfxParticleVariantAlpha
{
    public static float alpha(Interpolants i, float alphaShape, float colorAlpha, float keep)
    {
        return (saturate((keep * alphaShape) * mat(AlphaBrightness)) * colorAlpha) * vfxParticleNearMask(i);
    }
};

/// How far into the near mask the particle lies: 0 nearer than Near Mask Min, 1 past Max.
float vfxParticleNearMask(Interpolants i)
{
    return saturate(smoothCurve(saturate((-i.viewPosition().z - mat(NearMaskMin)) / (mat(NearMaskMax) - mat(NearMaskMin)))));
}

/// The uber's recolour: the dye ramp along the dyed alpha, or its first colour alone.
public interface IVfxParticleRecolor
{
    static float3 recolor(float3 tinted, float dyeT);
}

public struct VfxParticleRecolorUber : IVfxParticleRecolor
{
    public static float3 recolor(float3 tinted, float dyeT) { return vfx::uberRecolor(tinted, dyeT); }
};

public struct VfxParticleRecolorFirstDye : IVfxParticleRecolor
{
    public static float3 recolor(float3 tinted, float dyeT) { return vfx::uberRecolorFirstDye(tinted); }
};

/// The lit forward particle's variants: its graph (graphs/vfx/particle.slang) with the alpha A,
/// the recolour R and no fresnel.
public struct VfxParticleVariantForward<D : IVfxParticleDistortion, N : IVfxParticleNoise, X : IVfxParticleDissolve,
                                        A : IVfxParticleVariantAlpha, R : IVfxParticleRecolor, S : IVfxParticleShade>
    : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 noise = N.sample<D>(i, offset);
        float2 shapeUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_shape), offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        float alpha1 = matOn(Alpha1Inverse) ? 1.0 - shape : shape;
        portableClip(alpha1 - kShapeCutoff);

        float keep = X.keep<D>(i, offset, gap);
        float shaped = N.shaped(alpha1, noise);
        float dyeT = shaped * keep;
        float2 colorUv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                             vfxGradientClamp(float2(X.gradientU(shaped, dyeT), 1.0 - VfxParticleLayout.values(i).z)) :
                             D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv);
        float3 tinted = (mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz;
        float3 base = vfxHostileTint(R.recolor(tinted, dyeT));

        return vfxParticleForwardTail<S>(i, base, A.alpha(i, N.alphaShape(alpha1, noise), color.w, keep), gap);
    }
};

/// `environmentVFX_..._fakeDoF`: a fake depth of field, its shape out of focus up close (`14`)
/// and sharp past the near mask, then faded up close by Near Mask Opacity; a dissolve of fixed
/// harshness, the dye ramp's first colour, and no noise.
public struct VfxParticleFakeDoFForward<S : IVfxParticleShade> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float focus = vfxParticleNearMask(i);
        float bias = scene::mipBias() - 2.0;
        float sharp = vfx::shapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shape), bias).x;
        float blurred = vfx::blurredShapeMap.SampleBias(vfxShapeSampler, vfxParticlePair(i, D4_VFX_PAIR_shapeAlt), bias).x;
        float shape = (sharp - blurred) * focus + blurred;

        float value = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxParticlePair(i, D4_VFX_PAIR_dissolve)).x;
        float keep = saturate((VfxParticleLayout.dissolveAmount(i) * 2.0 - 1.0) + saturate(powExp2(value, mat(AlphaDissolvePowerMax))));
        float focused = shape * focus;
        float dyeT = ((shape - focused) * mat(NearMaskOpacity) + focused) * keep;
        float2 colorUv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                             float2((dyeT - shape) * mat(ColorDissolveInfluence) + shape, 1.0 - VfxParticleLayout.values(i).z) :
                             vfxParticlePair(i, D4_VFX_PAIR_color);
        float4 color = sampleMapWith(vfx::colorMap, vfxShapeSampler, colorUv);
        float3 tinted = (mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz;
        float3 base = vfxHostileTint(vfx::uberRecolorFirstDye(tinted));

        return vfxParticleForwardTail<S>(i, base, saturate(mat(AlphaBrightness) * dyeT) * color.w, gap);
    }
};

/// `_flowMap_lit`'s clock: the flow's phase per second, before Particle Flow Speed.
static const float kFlowMapTimeScale = 0.05;

/// Where `_flowMap_lit` reads a map along the flow: at a and b, blended by the weight when the
/// flow loops (Particle Flow Loop 1), else at b alone.
struct VfxParticleFlowedUv
{
    float2 a;
    float2 b;
    float weight;
    bool looped;

    /// The map's value from its reads at a and b.
    float blend(float atA, float atB) { return looped ? (atA - atB) * weight + atB : atB; }
};

/// The flow (`88`, on the distortion's pair) over the UV @p uv of a map moved by @p strength:
/// two phases half a period apart, each moving the UV back along the flow.
VfxParticleFlowedUv vfxParticleFlowed(Interpolants i, float2 uv, float strength)
{
    float2 flow = toSigned(sampleMap(flowMap, vfxParticlePair(i, D4_VFX_PAIR_distortion)).xy);
    float power = (strength * VfxParticleLayout.values(i).y) * mat(ParticleFlowPower);
    float2 step = float2(power * flow.x, -(flow.y * power));
    float t = (scene::time() * kFlowMapTimeScale) * mat(ParticleFlowSpeed);
    float phase = frac(t);
    VfxParticleFlowedUv f;
    f.looped = mat(ZSwitchParticleFlowLoop) == FlowLoop.Looped;
    f.a = uv - frac(t + 0.5) * step;
    f.b = uv - (f.looped ? phase * step : step);
    f.weight = abs((0.5 - phase) * 2.0);
    return f;
}

/// `_flowMap_lit`: every map read along the flow map, noise 1 (and noise 2 when @p kNoise2 is 1,
/// by Alpha Noise Multiplier) over the shape with no cut, a dissolve of fixed harshness, and the
/// colour from its map or a gradient along the shaped alpha.
public struct VfxParticleFlowMapForward<let kNoise2 : int, S : IVfxParticleShade> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxParticleFlowedUv d = vfxParticleFlowed(i, vfxParticlePair(i, D4_VFX_PAIR_dissolve), mat(UVDistortionDissolveStrength));
        float dissolve = d.blend(sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, d.a).x,
                                 sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, d.b).x);
        VfxParticleFlowedUv n1 = vfxParticleFlowed(i, vfxParticlePair(i, D4_VFX_PAIR_noise1), mat(UVDistortionNoise1Strength));
        float noise1 = n1.blend(sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, n1.a).x,
                                sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, n1.b).x);
        float white = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        float noise = noise1;
        if (kNoise2 != 0)
        {
            VfxParticleFlowedUv n2 = vfxParticleFlowed(i, vfxParticlePair(i, D4_VFX_PAIR_noise2), mat(UVDistortionNoise2Strength));
            float noise2 = n2.blend(sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, n2.a).x,
                                    sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, n2.b).x);
            noise = saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1);
            white = saturate((towardOne(noise2, mat(Noise2AlphaLerpToWhite)) * mat(AlphaNoiseMultiplier)) * white);
        }
        VfxParticleFlowedUv s = vfxParticleFlowed(i, vfxParticlePair(i, D4_VFX_PAIR_shape), mat(UVDistortionShapeStrength));
        float bias = scene::mipBias() - 2.0;
        float shape = s.blend(vfx::shapeMap.SampleBias(vfxShapeSampler, s.a, bias).x,
                              vfx::shapeMap.SampleBias(vfxShapeSampler, s.b, bias).x);

        float keep = saturate((VfxParticleLayout.dissolveAmount(i) * 2.0 - 1.0) + saturate(powExp2(dissolve, mat(AlphaDissolvePowerMax))));
        float shaped = saturate((mat(AlphaShapeNoiseMultiplier) * noise) * shape);
        float dyeT = keep * shaped;
        VfxParticleFlowedUv c = vfxParticleFlowed(i, vfxParticlePair(i, D4_VFX_PAIR_color), mat(UVDistortionColorStrength));
        float4 atA = sampleMapWith(vfx::colorMap, vfxNoiseSampler, c.a);
        float4 atB = sampleMapWith(vfx::colorMap, vfxNoiseSampler, c.b);
        float4 mapped = float4(c.blend(atA.x, atB.x), c.blend(atA.y, atB.y), c.blend(atA.z, atB.z), c.blend(atA.w, atB.w));
        float2 gradientUv = float2((dyeT - shaped) * mat(ColorDissolveInfluence) + shaped, 1.0 - VfxParticleLayout.values(i).z);
        float4 color = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                           sampleMapWith(vfx::colorMap, vfxShapeSampler, gradientUv) : mapped;
        float3 tinted = (mat(ColorGlobalTint).xyz * i.color0().xyz) * color.xyz;
        float3 base = vfxHostileTint(vfx::uberRecolor(tinted, dyeT));

        float alphaShape = saturate((shape * mat(AlphaShapeNoiseMultiplier)) * white);
        return vfxParticleForwardTail<S>(i, base, (alphaShape * keep) * color.w, gap);
    }
};

/// `_fakeReflection`'s rest normal [inferred]: its x and y, toward which Fake Reflection Normal
/// Strength takes the normal map's (z toward 1), and their offset from the map's doubled texel.
static const float kFakeReflectionRest = 0.21952;
static const float kFakeReflectionOffset = -1.21952;  // formula: -(1 + kFakeReflectionRest)

/// The forward tail (vfxParticleForwardTail) lit by VfxParticleShadeLitWith<E, B> with the
/// graph's @p glow.
float4 vfxParticleGlowTail<E : IVfxParticleEmission, B : IVfxParticleBackLight>(Interpolants i, float3 base, float alpha,
                                                                               float gap, float glow)
{
    float exposure = viewExposure();
    float faded = saturate(mat(AlphaBrightnessGlobal) * alpha) * i.color0().w;
    faded = faded * forward::softFade(gap, mat(AlphaSoftDistance));
    faded = matOn(UseAlphaSoftFadeOutDistance) ? faded * (1.0 - forward::softFade(gap, mat(AlphaSoftFadeOutDistance))) :
                                                 faded;
    faded = forward::thresholded(saturate(faded * forward::exposureAlpha(exposure)));
    return float4(VfxParticleShadeLitWith<E, B>.lit(i, base, alpha, exposure, glow), faded * mat(RemotePlayerAlphaFadeValue));
}

/// `_fakeReflection`: the forward particle with a reflection (`45`) added to its colour, read
/// where the view reflects off the normal map (`47`), masked by the alpha when Fake Reflection
/// Uses Alpha As Mask; its brightness by Fake Reflection Emissive Value glows. No fresnel, the
/// dissolve's keep first in the alpha.
public struct VfxParticleFakeReflectionForward<D : IVfxParticleDistortion, N : IVfxParticleNoise, B : IVfxParticleBackLight>
    : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 noise = N.sample<D>(i, offset);
        float2 shapeUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_shape), offset, mat(UVDistortionShapeStrength));
        float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
        float alpha1 = matOn(Alpha1Inverse) ? 1.0 - shape : shape;
        portableClip(alpha1 - kShapeCutoff);

        float keep = VfxParticleDissolveOn.keep<D>(i, offset, gap);
        float shaped = N.shaped(alpha1, noise);
        float dyeT = shaped * keep;
        float2 colorUv = mat(ZSwitchParticleColorMethod) == ColorMethod.Gradient ?
                             vfxGradientClamp(float2(VfxParticleDissolveOn.gradientU(shaped, dyeT), 1.0 - VfxParticleLayout.values(i).z)) :
                             D.move(vfxParticlePair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionShapeStrength));
        float4 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv);
        float alpha = (keep * N.alphaShape(alpha1, noise)) * color.w;

        float2 doubled = sampleMap(vfx::normalMap, vfxParticlePair(i, D4_VFX_PAIR_normal)).xy * 2.0;
        float2 flat = doubled - 1.0;
        float z = sqrt(max((1.0 - flat.x * flat.x) - flat.y * flat.y, 0.0));
        float3 n = float3((doubled + kFakeReflectionOffset) * mat(FakeReflectionNormalStrength) + kFakeReflectionRest,
                          (z - 1.0) * mat(FakeReflectionNormalStrength) + 1.0);
        float3 toEye = normalize(-i.viewPosition());
        float2 reflectedUv = (toEye.xy + vfxParticlePair(i, D4_VFX_PAIR_reflection)) - (dot(toEye, n) * 2.0) * n.xy;
        float3 reflection = saturate(sampleMap(vfx::fakeReflectionMap, reflectedUv).xyz * mat(FakeReflectionStrength));
        float3 masked = (matOn(FakeReflectionUsesAlphaAsMask) ? alpha : 1.0) * reflection;

        float3 tinted = (mat(ColorGlobalTint).xyz * i.color0().xyz) * (masked + color.xyz);
        float3 base = vfxHostileTint(vfx::uberRecolor(tinted, dyeT));
        return vfxParticleGlowTail<VfxParticleEmissionReflected, B>(i, base, alpha, gap, dot(masked, kRec709Luma));
    }
};
