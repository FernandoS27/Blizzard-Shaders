// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX uber's lit forward trail (V5, fork L), `vfx_ropeOrTrail_blend_uber_lit_pbr` and its
// `_motionBlur`, `_Alpha2Add` and `_pbrTex` forms (`_noiseAdditive`, `_translucent`): the unlit
// trail's maps, alpha and recolour (graphs/vfx/trail.slang) on the G-buffer rope's normal map
// and PBR constants or maps, lit per pixel (nodes/vfx/pixel_lighting.slang) under the fog
// volumes. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor";

/// The trail's noise: the actor's (IVfxNoise) on the maps' values, or (`_noiseAdditive`) each
/// map's value by its Alpha Multiply, the larger of the two taken.
public interface IVfxTrailNoise
{
    /// Noise 2 at @p uv (0 without it).
    static float sample(float2 uv);
    static float first(float value);
    static float second(float value);
    static float shape(float first, float second);
    static float alpha(float first, float second);
}

public struct VfxTrailNoise<N : IVfxNoise> : IVfxTrailNoise
{
    public static float sample(float2 uv) { return N.sample(uv); }
    public static float first(float value) { return value; }
    public static float second(float value) { return value; }
    public static float shape(float first, float second) { return N.shape(first, second); }
    public static float alpha(float first, float second) { return N.alpha(first, second); }
};

public struct VfxTrailNoiseLarger : IVfxTrailNoise
{
    public static float sample(float2 uv) { return sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, uv).x; }
    public static float first(float value) { return value * mat(Noise1AlphaMultiply); }
    public static float second(float value) { return value * mat(Noise2AlphaMultiply); }
    public static float shape(float first, float second) { return saturate(max(first, second)); }
    public static float alpha(float first, float second) { return saturate(max(first, second)); }
};

/// What the shape's alpha gains: nothing, or (`_Alpha2Add`) Alpha2 Add Strength of a second
/// alpha map (`14`) on a UV set of its own.
public interface IVfxTrailAlpha2
{
    static float add(Interpolants i, float shaped);
}

public struct VfxTrailAlpha2None : IVfxTrailAlpha2
{
    public static float add(Interpolants i, float shaped) { return shaped; }
};

public struct VfxTrailAlpha2Add : IVfxTrailAlpha2
{
    public static float add(Interpolants i, float shaped)
    {
        return mat(Alpha2AddStrength) * sampleMap(vfx::alpha2Map, vfxPair(i, D4_VFX_PAIR_alpha2)).x + shaped;
    }
};

/// `_Alpha2Add`'s colour gradient: its U the shape's alpha (with the second's) through the
/// dissolve, by Color Dissolve Influence, scaled by the colour fresnel.
public struct VfxTrailColorGradientAdd : IVfxRopeColor
{
    public static float3 color<D : IVfxRopeDistortion>(Interpolants i, float2 offset, float fresnel, float shaped,
                                                       float dissolve)
    {
        float gradientU = (mat(ColorDissolveInfluence) * (shaped * dissolve)) * fresnel;
        float2 uv = vfxGradientClamp(float2(gradientU, 1.0 - VfxRopeLayout.values(i).z));
        return sampleMapWith(vfx::colorMap, vfxNoiseSampler, uv).xyz * i.color0().xyz;
    }
};

/// Where the armour dye's ramp is read: along the shape's alpha, or (`_motionBlur`) at its first
/// colour alone.
public interface IVfxTrailDye
{
    static float3 recolor(float3 color, float dyeT);
}

public struct VfxTrailDyeAlong : IVfxTrailDye
{
    public static float3 recolor(float3 color, float dyeT) { return vfx::uberRecolor(color, dyeT); }
};

public struct VfxTrailDyeStart : IVfxTrailDye
{
    public static float3 recolor(float3 color, float dyeT) { return vfx::uberRecolorFirstDye(color); }
};

/// The lit trail's PBR inputs: the normal map on the noise maps' sampler, the glow and
/// Roughness as they are; or (`_pbrTex`) the normal, emissive mask and roughness maps, each
/// on its own UV set and moved by the distortion.
public interface IVfxTrailMaps
{
    /// The glow before the remote fade and the exposure.
    static float glow<D : IVfxRopeDistortion>(Interpolants i, float2 offset);
    static float4 normal<D : IVfxRopeDistortion>(Interpolants i, float2 offset);
    static float roughness<D : IVfxRopeDistortion>(Interpolants i, float2 offset);
}

public struct VfxTrailMapsConstant : IVfxTrailMaps
{
    public static float glow<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        return VfxRopeLayout.values(i).x;
    }
    public static float4 normal<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVNormal), D4_VFX_PAIR_normalPM, D4_VFX_PAIR_normal);
        return sampleMapWith(vfx::normalMap, vfxNoiseSampler, uv);
    }
    public static float roughness<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        return saturate(mat(Roughness));
    }
};

public struct VfxTrailMapsTextured : IVfxTrailMaps
{
    public static float glow<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVEmissive), D4_VFX_PAIR_maskPM, D4_VFX_PAIR_mask);
        return sampleMap(emissiveMaskMap, D.move(uv, offset, mat(UVDistortionEmissiveMapStrength))).x * VfxRopeLayout.values(i).x;
    }
    public static float4 normal<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVNormal), D4_VFX_PAIR_normalPM, D4_VFX_PAIR_normal);
        return sampleMap(vfx::normalMap, D.move(uv, offset, mat(UVDistortionNormal1Strength)));
    }
    public static float roughness<D : IVfxRopeDistortion>(Interpolants i, float2 offset)
    {
        float2 uv = vfxRopeUv(i, mat(PerMeterUVRoughness), D4_VFX_PAIR_roughnessPM, D4_VFX_PAIR_roughness);
        return saturate(mat(Roughness) * sampleMap(vfx::roughnessMap, D.move(uv, offset, mat(UVDistortionRoughness1Strength))).x);
    }
};

/// How the trail takes the light: in front alone, or (`_translucent`) through it from behind too,
/// tinted by Particle Translucency Color (w its strength) on the colour before its clamp. The
/// probes' cubes share the noise maps' sampler.
public interface IVfxTrailLight
{
    static float3 shade(pixellight::Pixel px, float3 emission, float3 color);
}

public struct VfxTrailLightFront : IVfxTrailLight
{
    public static float3 shade(pixellight::Pixel px, float3 emission, float3 color)
    {
        return pixellight::shade(px, emission, vfxNoiseSampler);
    }
};

public struct VfxTrailLightThrough : IVfxTrailLight
{
    public static float3 shade(pixellight::Pixel px, float3 emission, float3 color)
    {
        float4 tint = mat(ParticleTranslucencyColor);
        return pixellight::shadeTranslucent(px, emission, saturate((tint.w * color) * tint.xyz), vfxNoiseSampler);
    }
};

/// The lit forward trail: the unlit trail's surface as the albedo, its glow as the emission, a
/// normal map, Metalness and Roughness, then the frame's lights and the fog.
public struct VfxTrailLitForward<N : IVfxTrailNoise, D : IVfxRopeDistortion, C : IVfxRopeColor, Y : IVfxTrailDye,
                                 M : IVfxTrailMaps, A : IVfxTrailAlpha2, L : IVfxTrailLight> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float2 offset = D.offset(i);
        float2 dissolveUv = vfxRopeUv(i, mat(PerMeterUVDissolveMask), D4_VFX_PAIR_dissolvePM, D4_VFX_PAIR_dissolve);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler,
                                          D.move(dissolveUv, offset, mat(UVDistortionDissolveStrength))).x;
        float2 noise1Uv = vfxRopeUv(i, mat(PerMeterUVNoise1), D4_VFX_PAIR_noise1PM, D4_VFX_PAIR_noise1);
        float noise1 = N.first(sampleMapWith(vfx::noiseMap1, vfxNoiseSampler,
                                             D.move(noise1Uv, offset, mat(UVDistortionNoise1Strength))).x);
        float2 noise2Uv = vfxRopeUv(i, mat(PerMeterUVNoise2), D4_VFX_PAIR_noise2PM, D4_VFX_PAIR_noise2);
        float noise2 = N.second(N.sample(D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength))));
        float2 shapeUv = vfxRopeUv(i, mat(PerMeterUVAlpha1), D4_VFX_PAIR_shapePM, D4_VFX_PAIR_shape);
        shapeUv = D.moveFused(shapeUv, offset, mat(UVDistortionShapeStrength));
        float shape = matOn(PerMeterUVAlpha1) ? sampleMapWith(vfx::shapeMap, d4Sampler0, shapeUv).x :
                                                sampleMapWith(vfx::shapeMap, rampSampler, shapeUv).x;
        portableClip(shape - kShapeCutoff);

        float facing = vfxRopeFacing(i);
        float colorFresnel = vfxRopeFresnel(facing, mat(FresnelPowerColor), mat(FresnelSlopeColor), mat(FresnelInverseColor));
        float dissolve = vfx::uberDissolve(forward::uberDissolveAmount(VfxLayout.dissolveAmount(i), gap), dissolveMap);
        float shaped = A.add(i, saturate((shape * N.shape(noise1, noise2)) * mat(AlphaShapeNoiseMultiplier)));
        float3 color = C.color<D>(i, offset, colorFresnel, shaped, dissolve);
        float3 recolored = vfxHostileTint(Y.recolor(color, shaped * dissolve));
        float3 albedo = saturate(recolored);

        float white1 = towardOne(noise1, mat(Noise1AlphaLerpToWhite));
        float white2 = towardOne(noise2, mat(Noise2AlphaLerpToWhite));
        float shapedAlpha = A.add(i, saturate((mat(AlphaShapeNoiseMultiplier) * shape) * N.alpha(white1, white2))) * dissolve;
        float alpha = shapedAlpha * vfxRopeFresnel(facing, mat(FresnelPower), mat(FresnelSlope), mat(FresnelInverse));
        float exposure = viewExposure();
        alpha = saturate((alpha * forward::exposureAlpha(exposure)) * forward::softFade(gap, mat(AlphaSoftDistance)));
        alpha = forward::thresholded(saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w);

        float glow = mat(RemotePlayerAlphaFadeValue) * (M.glow<D>(i, offset) / exposure);
        float3 n = vfx::normalIntensity(unpackNormal(M.normal<D>(i, offset).xy));
        float3 P = i.viewPosition();
        pixellight::Pixel px = pixellight::pixel(P, normalize(tangentToView(n, i)), normalize(-P), albedo,
                                                 saturate(mat(Metalness)), M.roughness<D>(i, offset));
        float3 lit = L.shade(px, albedo * glow, recolored);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha * mat(RemotePlayerAlphaFadeValue));
    }
};
