// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' glass, drawn forward (V5 round 5, fork G): `igc_glass`, `igc_fluid_test` and
// `igc_glass_actor`. An env surface (its albedo world-dyed, its maps on their own sets) whose
// roughness map, cut against the dither noise, says where it is frosted; where it is clear and
// faces the eye it takes a faint tint, glows where the sun grazes it, and lets the probes'
// light through along the refracted ray (nodes/vfx/pixel_lighting_glass.slang); then the fog
// volumes. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent";

/// The glass's sets from TEXCOORD7: the metal and the albedo, the normal and the world dye's
/// mask, the roughness.
public struct VfxGlassUvs
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        env::OwnUvs u;
        split(i.texcoord7(), u.metal, u.maps.albedo);
        split(i.texcoord8(), u.normal, u.maps.dyeMask);
        u.roughness = i.texcoord9().xy;
        u.ao = float2(0.0, 0.0);
        return u;
    }
};

/// How the glass's rim lets light through: the fresnel's base to this power, by this scale.
public static const float kGlassThroughPower = 1.5;
public static const float kGlassThroughScale = 3.0;
/// The frosting's cut: the dither noise spread about this bias.
public static const float kGlassCutBias = -0.1;
/// The tint the clear glass takes over its colour.
public static const float kGlassClearTint = 0.003303;
/// The sun's glint: Env Emissive Multiplier by this, the sun's strength by this, and the
/// grazing angle to this power.
public static const float kGlassGlowScale = 0.1;
public static const float kGlassSunScale = 0.01;
public static const float kGlassSunPower = 10.0;

/// What a glass form changes: how far the dither noise spreads its cut; the light's roughness
/// from the kept roughness (before its saturate) and the frosting's; the pixel; its emission
/// (or none) from its albedo and the sun's glint; its alpha.
public interface IVfxGlassForm
{
    static float cutSpread();
    static float lightRoughness(float kept, float frost);
    static pixellight::Pixel pixel(float3 P, float3 N, float3 color, float metal, float roughness);
    static bool emissive();
    static float3 emission(Interpolants i, float2 albedoUv, float3 lit, float glint);
    static float alpha(float baseAlpha);
}

/// The glass's spread of its cut.
public static const float kGlassCutSpread = 0.2;

/// `igc_glass` (@p Emissive: its sun's glint glows) and `igc_fluid_test` (it does not): the
/// frosting's roughness lit, pixellight's pixel, the albedo's alpha.
public struct VfxGlassScene<let Emissive : bool> : IVfxGlassForm
{
    public static float cutSpread() { return kGlassCutSpread; }
    public static float lightRoughness(float kept, float frost) { return frost; }
    public static pixellight::Pixel pixel(float3 P, float3 N, float3 color, float metal, float roughness)
    {
        return pixellight::pixel(P, N, normalize(-P), color, metal, roughness);
    }
    public static bool emissive() { return Emissive; }
    public static float3 emission(Interpolants i, float2 albedoUv, float3 lit, float glint) { return lit * glint; }
    public static float alpha(float baseAlpha) { return baseAlpha; }
};

/// The actor glass's spread of its cut.
public static const float kGlassActorCutSpread = 0.1;

/// `igc_glass_actor`: the kept roughness by IGC Roughness Contrast lit; its dielectric's
/// specular colour of Specular Reflectance; the albedo map's red glowing by emissive multiplier;
/// the albedo's alpha by Alpha Brightness Global.
public struct VfxGlassActor : IVfxGlassForm
{
    public static float cutSpread() { return kGlassActorCutSpread; }
    public static float lightRoughness(float kept, float frost) { return saturate(mat(IGCRoughnessContrast) * kept); }
    public static pixellight::Pixel pixel(float3 P, float3 N, float3 color, float metal, float roughness)
    {
        return actorlight::pixel(P, N, normalize(-P), color, metal, roughness, saturate(mat(SpecularReflectance)));
    }
    public static bool emissive() { return true; }
    public static float3 emission(Interpolants i, float2 albedoUv, float3 lit, float glint)
    {
        return lit * (mat(EmissiveMultiplier) * sampleMap(albedo, albedoUv).x);
    }
    public static float alpha(float baseAlpha) { return mat(AlphaBrightnessGlobal) * baseAlpha; }
};

/// The glass of form @p S, its normal turned by @p F: frosted where its roughness map reaches
/// the cut (Internal Opacity Mult, spread by the dither noise), else clear; where the clear
/// share (by the fresnel's, Fresnel Power and Slope) is half or more, its light passes through,
/// tinted by Translucency Color and stronger on the rim, and the sun's glint (Env Emissive
/// Multiplier) brightens it. Fogged with the volumes.
public struct VfxActorGlass<S : IVfxGlassForm, F : IVfxLitFacing> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 P = i.viewPosition();
        float2 pixel = i.position().xy;
        env::OwnUvs uv = VfxGlassUvs.uvs(i);
        float3 n = tangentToView(unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy), i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);

        // The fresnel's base, its own normalize of the unit view direction; on two sides where
        // Fresnel Double Sided says.
        float facing = dot(normalize(normalize(-P)), normalize(n));
        float edge = (1.0 - facing) - (abs(facing) - facing) * (matOff(FresnelDoubleSided) ? 0.0 : 1.0);
        float rim = saturate(powExp2(edge, mat(FresnelPower)) * mat(FresnelSlope));
        float through = saturate(saturate(powExp2(edge, kGlassThroughPower) * kGlassThroughScale) + 0.5);

        float rough = sampleMap(roughness, uv.pick(uv.roughness)).x;
        float cut = saturate(ditherNoise(pixel) * S.cutSpread() + kGlassCutBias + mat(InternalOpacityMult));
        float kept = (rough < cut ? 0.0 : 1.0) * rough;
        float frost = saturate(kept);
        float clear = (1.0 - frost) * (1.0 - rim);
        float refracts = clear < 0.5 ? 0.0 : 1.0;
        float sun = mat(EnvEmissiveMultiplier) * kGlassGlowScale * saturate(scene::sunStrength() * kGlassSunScale) *
                    powExp2(1.0 - dot(scene::sunDirection(), n), kGlassSunPower);
        float glint = saturate(sun) * refracts;
        float strength = through * refracts;
        float3 tinted = saturate(color + mat(TranslucencyColor).rgb);

        float metallic = sampleMap(metal, uv.pick(uv.metal)).x;
        float3 lit = saturate((color * glint + color) + (kGlassClearTint - color) * clear);
        float3 translucency = saturate(tinted * strength);
        pixellight::Pixel px = S.pixel(P, F.turn(normalize(n), i), lit, saturate(metallic - metallic * frost),
                                       S.lightRoughness(kept, frost));
        float3 shaded = glasslight::shade(px, S.emission(i, uv.maps.albedo, lit, glint), S.emissive(), translucency,
                                          refracts, passSampler3);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(shaded, P, i.fog().x, VfxForwardLayout.fogDensity(i), pixel, passSampler1,
                                             exposureSampler),
                      S.alpha(base.a));
    }
};

/// The stained glass's view-space distortion, and its cut (in the alpha).
public property Texture2D<float4> stainedGlassDistortionMap { get { return tex97; } }
public property Texture2D<float4> stainedGlassCutMap { get { return tex108; } }

/// The stained glass's sets from TEXCOORD8: the metal and the occlusion's own, the albedo and
/// where the distortion is read, the occlusion's third and second sets, the normal and the cut,
/// the world dye's mask and the roughness.
public struct VfxStainedGlassUvs
{
    public static float2 albedo(Interpolants i) { return i.texcoord9().xy; }
    public static float2 distortion(Interpolants i) { return i.texcoord9().zw; }
    public static float2 cut(Interpolants i) { return i.texcoord11().zw; }
    public static float2 roughness(Interpolants i) { return i.texcoord12().zw; }

    /// The own sets, the standard maps on @p mapsUv where StandardTextureUVType is 0.
    public static env::OwnUvs uvs(Interpolants i, float2 mapsUv)
    {
        env::OwnUvs u;
        u.maps.albedo = mapsUv;
        split(i.texcoord8(), u.metal, u.ao);
        split(i.texcoord10(), u.maps.aoThird, u.maps.aoSecond);
        u.normal = i.texcoord11().xy;
        split(i.texcoord12(), u.maps.dyeMask, u.roughness);
        return u;
    }
};

/// `IGC_def_Transparent_StainedGlass`: the albedo shifted by the distortion map (read along the
/// vertex normal, by Env Viewspace Effect Scale), as far as Env UV Distortion Distance from Env
/// Offset U and V and as the roughness map lets it, world-dyed; toward the plain albedo by Env
/// UV Distortion Influence. Its standard maps on the shifted UV or their own sets; cut where
/// the cut map's alpha is half or under; its alpha the shifted albedo's by Alpha Brightness
/// Global; no emission.
public struct VfxLitFrontStainedGlass : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float2 d = sampleMap(stainedGlassDistortionMap, mat(EnvViewspaceEffectScale) * i.viewNormal().xy +
                                                            VfxStainedGlassUvs.distortion(i)).xy;
        float2 offset = float2(mat(EnvOffsetU) + mat(EnvUVDistortionDistance) * d.x,
                               mat(EnvOffsetV) + mat(EnvUVDistortionDistance) * d.y);
        float mask = sampleMap(roughness, VfxStainedGlassUvs.roughness(i)).x;
        // As the program has it: the offset less its own swap.
        float2 shifted = mask * (offset - offset.yx) + VfxStainedGlassUvs.albedo(i);
        float4 base = sampleMap(albedo, shifted);
        env::OwnUvs uv = VfxStainedGlassUvs.uvs(i, shifted);
        float3 dyed = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        float3 plain = sampleMap(albedo, VfxStainedGlassUvs.albedo(i)).rgb;
        float cut = sampleMap(stainedGlassCutMap, VfxStainedGlassUvs.cut(i)).w;
        float3 n = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);

        VfxLitSurface s;
        s.normal = tangentToView(n, i);
        s.roughness = sampleMap(roughness, uv.pick(uv.roughness)).x;
        s.metal = sampleMap(metal, uv.pick(uv.metal)).x;
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.alpha = mat(AlphaBrightnessGlobal) * base.a;
        s.albedo = lerp(plain, dyed, mat(EnvUVDistortionInfluence));
        portableClip(cut > 0.5 ? 1.0 : -1.0);
        s.albedo = saturate(s.albedo);
        s.metal = saturate(s.metal);
        s.roughness = saturate(s.roughness);
        s.ao = saturate(s.ao);
        s.emission = 0.0;
        return s;
    }
};
