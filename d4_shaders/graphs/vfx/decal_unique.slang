// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unique effect decals (V7): `vfx_decal_unique_interactives` and its siblings, a full PBR set
// under a mask that dissolves, and the decals of single effects that keep to the same parts. Their
// root is roots/vfx/decal_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/decal";

/// The dissolve of the unique decals, its map's value @p map.
float vfxDecalUniqueKeep(float map) { return decalcut::dissolved(decal::dissolveAmount(), map); }

/// What the ground keeps of an interactive: the navmesh about it, by Nav Mesh Alpha Control, eats
/// what the dissolve map @p map leaves dark.
float vfxDecalUniqueGround(DecalPixel p, float map)
{
    float navmesh = navmeshMap.Sample(passSampler1, scene::navmeshUv(p.world.xy)).x;
    return powExp2(saturate(navmesh * 2.0 - map), mat(NavMeshAlphaControl));
}

/// The colour @p color by the decal's, recoloured.
float3 vfxDecalUniqueColor(float3 color) { return vfxHostileTint(vfx::damageRemap(vfx::grade(color * decal::color()))); }

/// RT1.z's emission of the glow @p glow under the alpha @p alpha.
float vfxDecalUniqueEmission(float glow, float alpha)
{
    return mat(RemotePlayerAlphaFadeValue) * (decal::maskedGlow(glow, alpha) / viewExposure());
}

/// A decal's normal map, in view space.
float3 vfxDecalUniqueNormal(DecalPixel p, Interpolants i)
{
    return decal::viewNormal(i, unpackNormal(sampleMap(normal, p.uv(D4_VFX_PAIR_normal)).xy));
}

/// `vfx_decal_unique_interactives`: its colour recoloured, its mask (`19`) by the dissolve and the
/// colour's alpha.
public struct VfxDecalInteractives : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float4 color = sampleMap(albedo, p.uv(D4_VFX_PAIR_color));
        float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, p.uv(D4_VFX_PAIR_dissolve)).x;
        float mask = vfx::decalMaskMap.SampleBias(rampSampler, p.uv(D4_VFX_PAIR_mask), scene::mipBias() - 2.0).x;
        float ground = vfxDecalUniqueGround(p, dissolve);
        float alpha = saturate(((mask * color.w) * vfxDecalUniqueKeep(dissolve)) * mat(AlphaBrightnessGlobal));
        alpha = saturate((alpha * decal::alpha()) * ground);
        float glow = sampleMap(emissiveMaskMap, p.uv(D4_VFX_PAIR_emissive)).x * decal::glow();

        DecalSurface s;
        s.albedo = vfxDecalUniqueColor(color.xyz);
        s.roughness = sampleMap(roughness, p.uv(D4_VFX_PAIR_roughness)).x;
        s.metal = gbuffer::encodeMetalOver(sampleMap(metal, p.uv(D4_VFX_PAIR_metal)).x, mat(SpecularReflectance));
        s.ao = sampleMap(ao, p.uv(D4_VFX_PAIR_ao)).x;
        s.normal = vfxDecalUniqueNormal(p, i);
        s.emission = vfxDecalUniqueEmission(glow, alpha);
        s.alpha = alpha;
        return s;
    }
};

/// `_nonSDF`: the interactive on any ground, without a metal map.
public struct VfxDecalInteractivesAnywhere : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float4 color = sampleMap(albedo, p.uv(D4_VFX_PAIR_color));
        float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, p.uv(D4_VFX_PAIR_dissolve)).x;
        float mask = vfx::decalMaskMap.SampleBias(rampSampler, p.uv(D4_VFX_PAIR_mask), scene::mipBias() - 2.0).x;
        float alpha = saturate(((mask * color.w) * vfxDecalUniqueKeep(dissolve)) * mat(AlphaBrightnessGlobal));
        alpha = saturate(alpha * decal::alpha());
        float glow = sampleMap(emissiveMaskMap, p.uv(D4_VFX_PAIR_emissive)).x * decal::glow();

        DecalSurface s;
        s.albedo = vfxDecalUniqueColor(color.xyz);
        s.roughness = sampleMap(roughness, p.uv(D4_VFX_PAIR_roughness)).x;
        s.metal = gbuffer::encodeMetalOver(0.0, mat(SpecularReflectance));
        s.ao = sampleMap(ao, p.uv(D4_VFX_PAIR_ao)).x;
        s.normal = vfxDecalUniqueNormal(p, i);
        s.emission = vfxDecalUniqueEmission(glow, alpha);
        s.alpha = alpha;
        return s;
    }
};

/// `_emisControl`: the glow map, raised to Alpha Power between Emissive Min and Max, also takes the
/// colour from Env Emissive Color 2 to its map's; the mask lies on the colour's set.
public struct VfxDecalInteractivesGlowing : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float glowMap = sampleMap(emissiveMaskMap, p.uv(D4_VFX_PAIR_emissive)).x;
        float glow = (mat(EmissiveMax) - mat(EmissiveMin)) * powExp2(glowMap, mat(AlphaPower)) + mat(EmissiveMin);
        float4 color = sampleMap(albedo, p.uv(D4_VFX_PAIR_color));
        color.xyz = lerp(mat(EnvEmissiveColor2).xyz, color.xyz, saturate(glow));
        float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, p.uv(D4_VFX_PAIR_dissolve)).x;
        float mask = vfx::decalMaskMap.SampleBias(rampSampler, p.uv(D4_VFX_PAIR_color), scene::mipBias() - 2.0).x;
        float ground = vfxDecalUniqueGround(p, dissolve);
        float alpha = saturate(((mask * color.w) * vfxDecalUniqueKeep(dissolve)) * mat(AlphaBrightnessGlobal));
        alpha = saturate((alpha * decal::alpha()) * ground);

        DecalSurface s;
        s.albedo = vfxDecalUniqueColor(color.xyz);
        s.roughness = sampleMap(roughness, p.uv(D4_VFX_PAIR_roughness)).x;
        s.metal = gbuffer::encodeMetalOver(0.0, mat(SpecularReflectance));
        s.ao = sampleMap(ao, p.uv(D4_VFX_PAIR_ao)).x;
        s.normal = vfxDecalUniqueNormal(p, i);
        s.emission = vfxDecalUniqueEmission((glow * decal::glow()) * mat(EmissiveMultiplier), alpha);
        s.alpha = alpha;
        return s;
    }
};

/// The stroke's reach (Stroke Distance is in hundredths of the map) and where the sum of what lies
/// about a point starts and stops drawing it: from 0.15 to 0.2.
static const float kStrokeReach = 0.01;
static const float kStrokeStart = 0.15;
static const float kStrokeScale = 20.000002;

/// `_emisControl_stroke`: a stroke about the map's shape (x), its colour and glow each from an
/// inner to an outer value.
public struct VfxDecalInteractivesStroked : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float2 uv = p.uv(D4_VFX_PAIR_color);
        float around = shapeAround(uv, mat(StrokeDistance) * kStrokeReach) - kStrokeStart;
        float outer = smoothCurve(saturate((around - sampleMap(albedo, uv).x) * kStrokeScale));
        float3 color = lerp(mat(EnvColorInner).xyz, mat(EnvColorOuter).xyz, outer);
        float dissolve = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, p.uv(D4_VFX_PAIR_dissolve)).x;
        float ground = vfxDecalUniqueGround(p, dissolve);
        float drawn = smoothScaled(saturate(around * kStrokeScale), vfxDecalUniqueKeep(dissolve));
        float alpha = saturate(drawn * mat(AlphaBrightnessGlobal));
        alpha = saturate((alpha * decal::alpha()) * ground);
        float glow = (mat(EmissiveMultiplier) * decal::glow()) * lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), outer);

        DecalSurface s;
        s.albedo = vfxDecalUniqueColor(color);
        s.roughness = sampleMap(roughness, p.uv(D4_VFX_PAIR_roughness)).x;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = sampleMap(ao, p.uv(D4_VFX_PAIR_ao)).x;
        s.normal = vfxDecalUniqueNormal(p, i);
        s.emission = vfxDecalUniqueEmission(glow, alpha);
        s.alpha = alpha;
        return s;
    }

    /// The shape's sum over the eight points @p reach about @p uv.
    static float shapeAround(float2 uv, float reach)
    {
        float left = uv.x - reach, right = reach + uv.x, up = uv.y - reach, down = reach + uv.y;
        float beside = shape(float2(left, uv.y));
        float sum = shape(float2(left, down)) + beside;
        sum = sum + shape(float2(uv.x, down));
        sum = sum + shape(float2(right, down));
        sum = sum + shape(float2(right, uv.y));
        sum = sum + shape(float2(right, up));
        sum = sum + shape(float2(uv.x, up));
        return saturate(sum + shape(float2(left, up)));
    }

    static float shape(float2 uv) { return albedo.SampleLevel(passSampler3, uv, 0.0).x; }
};

/// `vfx_decal_unique_normalAOOnly`: a black scar's normal and occlusion, under a shape by a noise, a
/// dissolve and a swipe (`14`).
public struct VfxDecalScar : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float dissolve = vfxDecalUniqueKeep(sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, p.uv(D4_VFX_PAIR_dissolve)).x);
        float noise = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, p.uv(D4_VFX_PAIR_noise1)).x;
        float swipe = decalcut::swiped(decal::strength(), sampleMap(vfx::alpha2Map, p.uv(D4_VFX_PAIR_swipe)).x);
        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, p.uv(D4_VFX_PAIR_shape)).x;
        float shaped = saturate((mat(AlphaShapeNoiseMultiplier) * towardOne(noise, mat(Noise1AlphaLerpToWhite))) * shape);

        DecalSurface s;
        s.albedo = float3(0.0, 0.0, 0.0);
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = sampleMap(ao, p.uv(D4_VFX_PAIR_ao)).x;
        s.normal = decal::viewNormal(i, vfx::normalIntensity(unpackNormal(sampleMap(normal, p.uv(D4_VFX_PAIR_normal)).xy)));
        s.emission = 0.0;
        s.alpha = vfxDecalGrounded(p, saturate(((shaped * dissolve) * swipe) * mat(AlphaBrightnessGlobal)));
        return s;
    }
};

/// The dissolve map @p map where the decal's amount, 0..1, softens its power instead.
float vfxDecalSoftened(float map)
{
    float power = mat(AlphaDissolvePowerMax);
    return powExp2(map, power - power * decal::dissolveAmount());
}

/// `decal_particle_footStep_residual_liquid`: a wet footprint, its edge where the navmesh ends by
/// Alpha Power Tightness.
public struct VfxDecalFootstep : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float3 color = sampleMap(albedo, p.uv(D4_VFX_PAIR_color)).xyz;
        float map = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, p.uv(D4_VFX_PAIR_dissolve)).x;
        float dissolve = saturate(saturate(vfxDecalSoftened(map)) * 2.0);
        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, p.uv(D4_VFX_PAIR_shape)).x;
        float alpha = vfxDecalGrounded(p, saturate((shape * dissolve) * mat(AlphaBrightnessGlobal)));
        float navmesh = navmeshMap.Sample(passSampler1, scene::navmeshUv(p.world.xy)).x;

        DecalSurface s;
        s.albedo = vfxDecalUniqueColor(color);
        s.roughness = sampleMap(vfx::roughnessMap, p.uv(D4_VFX_PAIR_roughness)).x;
        s.metal = gbuffer::encodeMetalOver(0.0, mat(SpecularReflectance));
        s.ao = 1.0;
        s.normal = decal::viewNormal(i, vfx::normalIntensity(unpackNormal(sampleMap(normal, p.uv(D4_VFX_PAIR_normal)).xy)));
        s.emission = 0.0;
        s.alpha = saturate(alpha * powExp2(navmesh, mat(AlphaPowerTightness)));
        return s;
    }
};

/// `DEPRECATED_decal_AO_normalOnly`: a black scar's normal and occlusion under a shape, a dissolve
/// and a swipe (`14`) that cuts, whole or nothing.
public struct VfxDecalScarOld : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float map = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, p.uv(D4_VFX_PAIR_dissolve)).x;
        float dissolve = clamp(vfxDecalSoftened(map) * 2.0, 0.0, 1.0);
        float shape = sampleMapWith(vfx::shapeMap, vfxShapeSampler, p.uv(D4_VFX_PAIR_shape)).x;
        float swipe = sampleMap(vfx::alpha2Map, p.uv(D4_VFX_PAIR_swipe)).x + decal::strength() >= 1.0 ? 1.0 : 0.0;

        DecalSurface s;
        s.albedo = float3(0.0, 0.0, 0.0);
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = sampleMap(ao, p.uv(D4_VFX_PAIR_ao)).x;
        s.normal = vfxDecalUniqueNormal(p, i);
        s.emission = 0.0;
        s.alpha = (((decal::alpha() * decal::endFade(p)) * dissolve) * shape) * swipe;
        return s;
    }
};

/// `effectDecal_normalColorRoughAOEmis_pbr`: the environment's pulsing glow (nodes/env/pulse.slang)
/// as a decal, its noise (`19`) and detail normal on sets of their own.
public struct VfxDecalPulsing : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        float wave = (mat(Max) - mat(Min)) * 0.5 * (cos((scene::time() * 0.5) * mat(SpeedEmissivePulsing)) + 1.0) + mat(Min);
        float2 uv = p.uv(D4_VFX_PAIR_color);
        float glow = (mat(EmissiveMultiplier) * (mat(EmissiveMin) + noise(p) * wave)) * mask(sampleMap(emissiveMaskMap, uv).x);
        float heat = saturate(glow);

        float4 map = sampleMap(albedo, uv);
        float3 ramp = sampleMapWith(vfx::gradientMap, passSampler1, float2(heat, 0.0)).xyz;
        float3 color = lerp(map.xyz, mat(Color).xyz, mat(ColorLerp) * wave);
        color = helltideDesaturate(lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * heat));
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
        float edge = saturate(((mat(AlphaTestSoftness) + map.w) - mat(AlphaTestThreshold)) / mat(AlphaTestSoftness));

        DecalSurface s;
        s.albedo = lerp(color, shifted, lerp(1.0, map.w, mat(UseAlphaColorAsHSVMask)));
        s.roughness = sampleMap(roughness, uv).x;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = sampleMap(ao, uv).x;
        s.normal = decal::viewNormal(i, normalize(env::detailNormal(unpackNormal(sampleMap(normal, uv).xy),
            unpackNormal(sampleMap(detailNormalMap1, p.uv(D4_VFX_PAIR_detailNormal)).xy))));
        s.emission = dayNightEmissive() * glow;
        s.alpha = saturate(smoothScaled(edge, map.w) * mat(AlphaMultipler));
        return s;
    }

    /// The noise map read twice, scrolling apart by Speed1, raised to Power.
    static float noise(DecalPixel p)
    {
        float scroll = scene::time() * mat(Speed1);
        float first = sampleMap(vfx::decalMaskMap, decal::uv(D4_VFX_PAIR_mask, p.across - scroll * env::kNoiseDrift)).x;
        float second = sampleMap(vfx::decalMaskMap, decal::uv(D4_VFX_PAIR_mask, scroll + p.across * env::kNoiseSecondTiling)).x;
        return saturate(powExp2(first * 2.0 * second, mat(Power)));
    }

    /// The glow map @p map, by Use Sharpen a step at Sharpen Middle Value.
    static float mask(float map)
    {
        float sharpen = min(mat(SharpenMiddleValue), mat(SharpenWidth));
        return matOn(UseSharpen) ? saturate(((sharpen - mat(SharpenMiddleValue)) + map) / (sharpen * 2.0)) : map;
    }
};
