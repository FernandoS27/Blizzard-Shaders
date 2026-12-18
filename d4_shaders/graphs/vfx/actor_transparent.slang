// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit transparent surfaces of ordinary actors and props, drawn forward (V5 round 3, fork E):
// `actor_transparent_pbr` and its family. Each shader's front lays out a PBR surface (its maps
// on the mesh's UV pairs from TEXCOORD7, `D4_FWD_PAIR_<map>`), which a light policy lights per
// pixel: most under their ambient occlusion (nodes/vfx/actor_lighting.slang), the spirit realm
// by pixellight's own; then the fog volumes. Its root is roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_blend_lit";

// Each map's UV pair, counted from TEXCOORD7's xy (the translator's, by shader).
#ifndef D4_FWD_PAIR_albedo
#define D4_FWD_PAIR_albedo 0
#endif
#ifndef D4_FWD_PAIR_normal
#define D4_FWD_PAIR_normal 0
#endif
#ifndef D4_FWD_PAIR_roughness
#define D4_FWD_PAIR_roughness 0
#endif
#ifndef D4_FWD_PAIR_metal
#define D4_FWD_PAIR_metal 0
#endif
#ifndef D4_FWD_PAIR_ao
#define D4_FWD_PAIR_ao 0
#endif
#ifndef D4_FWD_PAIR_emissive
#define D4_FWD_PAIR_emissive 0
#endif
#ifndef D4_FWD_PAIR_clip
#define D4_FWD_PAIR_clip 0
#endif
#ifndef D4_FWD_PAIR_noise
#define D4_FWD_PAIR_noise 0
#endif
#ifndef D4_FWD_PAIR_emissive2
#define D4_FWD_PAIR_emissive2 0
#endif
#ifndef D4_FWD_PAIR_distortion
#define D4_FWD_PAIR_distortion 0
#endif
#ifndef D4_FWD_PAIR_detail
#define D4_FWD_PAIR_detail 0
#endif
#ifndef D4_FWD_PAIR_noise2
#define D4_FWD_PAIR_noise2 0
#endif

/// Where the maps of a lit transparent surface read the mesh's UVs.
public struct VfxLitSurfaceUvs
{
    [ForceInline] public static float2 at(Interpolants i, int pair) { return vfxPackedPair(i, 7, pair); }
    [ForceInline] public static float2 albedo(Interpolants i) { return at(i, D4_FWD_PAIR_albedo); }
    [ForceInline] public static float2 normal(Interpolants i) { return at(i, D4_FWD_PAIR_normal); }
    [ForceInline] public static float2 roughness(Interpolants i) { return at(i, D4_FWD_PAIR_roughness); }
    [ForceInline] public static float2 metal(Interpolants i) { return at(i, D4_FWD_PAIR_metal); }
    [ForceInline] public static float2 ao(Interpolants i) { return at(i, D4_FWD_PAIR_ao); }
    [ForceInline] public static float2 emissive(Interpolants i) { return at(i, D4_FWD_PAIR_emissive); }
    [ForceInline] public static float2 clip(Interpolants i) { return at(i, D4_FWD_PAIR_clip); }
    [ForceInline] public static float2 noise(Interpolants i) { return at(i, D4_FWD_PAIR_noise); }
    /// The emissive mask's second set, where zSwitch UVsets Emissive is 1.
    [ForceInline] public static float2 emissive2(Interpolants i) { return at(i, D4_FWD_PAIR_emissive2); }
    [ForceInline] public static float2 distortion(Interpolants i) { return at(i, D4_FWD_PAIR_distortion); }
    /// The detail normal map's.
    [ForceInline] public static float2 detail(Interpolants i) { return at(i, D4_FWD_PAIR_detail); }
    /// The noise's second set, where its UV switch is 1.
    [ForceInline] public static float2 noise2(Interpolants i) { return at(i, D4_FWD_PAIR_noise2); }
};

/// The other interpolants a front reads: the object position (TEXCOORD7, where the UV pairs
/// start later), the vertex normal alone, and the colour a vertex animation texture gives
/// (TEXCOORD8).
public struct VfxLitSurfaceLayout
{
    [ForceInline] public static float4 objectPosition(Interpolants i) { return i.texcoord7(); }
    [ForceInline] public static float3 vertexNormal(Interpolants i) { return i.texcoord1().xyz; }
    [ForceInline] public static float4 animatedColor(Interpolants i) { return i.texcoord8(); }
    /// The spirit's veil offset along it [inferred: per vertex, by its x].
    [ForceInline] public static float veilOffset(Interpolants i) { return i.texcoord9().x; }
};

/// What a lit transparent surface gives the light: its albedo, view-space normal (not yet
/// unit, nor turned on a back face), roughness, metal, ambient occlusion, emission (before the
/// frame's scale) and alpha.
public struct VfxLitSurface
{
    public float3 albedo;
    public float3 normal;
    public float roughness;
    public float metal;
    public float ao;
    public float3 emission;
    public float alpha;
};

/// The PBR maps the family's fronts read alike: the tangent normal map turned into the view, the
/// albedo, and the roughness, metal, ambient occlusion and emissive mask maps' red.
public struct VfxLitMaps
{
    public float3 viewNormal;
    public float4 base;
    public float rough, metallic, occlusion, glow;

    [ForceInline] public __init(Interpolants i)
    {
        viewNormal = tangentToView(unpackNormal(sampleMap(normal, VfxLitSurfaceUvs.normal(i)).xy), i);
        base = sampleMap(albedo, VfxLitSurfaceUvs.albedo(i));
        rough = sampleMap(roughness, VfxLitSurfaceUvs.roughness(i)).x;
        metallic = sampleMap(metal, VfxLitSurfaceUvs.metal(i)).x;
        occlusion = sampleMap(ao, VfxLitSurfaceUvs.ao(i)).x;
        glow = sampleMap(emissiveMaskMap, VfxLitSurfaceUvs.emissive(i)).x;
    }

    /// Every map at one @p uv.
    [ForceInline] public __init(Interpolants i, float2 uv)
    {
        viewNormal = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        base = sampleMap(albedo, uv);
        rough = sampleMap(roughness, uv).x;
        metallic = sampleMap(metal, uv).x;
        occlusion = sampleMap(ao, uv).x;
        glow = sampleMap(emissiveMaskMap, uv).x;
    }

    /// The surface of these maps in @p color, its roughness by @p roughnessScale; the emissive
    /// mask glowing in the colour, the albedo's alpha by Alpha Brightness Global.
    [ForceInline] public VfxLitSurface surface(float3 color, float roughnessScale)
    {
        VfxLitSurface s;
        s.albedo = saturate(color);
        s.normal = viewNormal;
        s.roughness = saturate(rough * roughnessScale);
        s.metal = saturate(metallic);
        s.ao = saturate(occlusion);
        s.emission = s.albedo * glow;
        s.alpha = base.a * mat(AlphaBrightnessGlobal);
        return s;
    }
};

/// A shader's front: its surface.
public interface IVfxLitFront
{
    static VfxLitSurface surface(Interpolants i);
}

/// `actor_transparent_pbr`: the PBR maps, Env Roughness Multiplier on the roughness; cut where its
/// clip mask is half or under.
public struct VfxLitFrontPbr : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitMaps m = VfxLitMaps(i);
        float clipMask = sampleMap(vfx::clipMaskMap, VfxLitSurfaceUvs.clip(i)).x;
        portableClip(clipMask > 0.5 ? 1.0 : -1.0);
        return m.surface(m.base.rgb, mat(EnvRoughnessMultiplier));
    }
};

/// `actor_transparent_pbr_doublesided`: the PBR maps as they are.
public struct VfxLitFrontPbrPlain : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitMaps m = VfxLitMaps(i);
        return m.surface(m.base.rgb, 1.0);
    }
};

/// `actor_transparent_pbr_erode`: the albedo darkened by IGC_ScalarFrame.
public struct VfxLitFrontPbrErode : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitMaps m = VfxLitMaps(i);
        return m.surface(m.base.rgb * (1.0 - mat(IGCScalarFrame)), 1.0);
    }
};

/// `npc_transparent`: the actor's rim glow (nodes/actor/nodes.slang) at the object's height in
/// its bounds lays the override colour over the albedo, by the colour's alpha byte, and glows
/// with the emissive mask.
public struct VfxLitFrontNpc : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitMaps m = VfxLitMaps(i);
        float rim = actor::rimGlow(normalize(m.viewNormal), actor::boundsHeight(VfxLitSurfaceLayout.objectPosition(i)));
        float4 over = actor::overrideColor();
        float weight = (rim * kByteStep) * float(asuint(actor::surfaceState().z) >> 24);
        VfxLitSurface s = m.surface(lerp(m.base.rgb, over.rgb, weight), 1.0);
        s.emission = s.albedo * (m.glow + rim);
        return s;
    }
};

/// The IGC PBR maps: the normal map's tilt by IGC Normal Intensity, the roughness map's contrast
/// (IGC Roughness Contrast) and intensity (IGC Roughness Intensity), the emissive mask on the set
/// zSwitch UVsets Emissive picks by IGC Emissive Multiplier; the albedo, metal and occlusion as
/// VfxLitMaps reads them.
public struct VfxLitIgcMaps
{
    public float3 viewNormal;
    public float4 base;
    public float rough, metallic, occlusion, glow;

    [ForceInline] public __init(Interpolants i)
    {
        float3 n = unpackNormal(sampleMap(normal, VfxLitSurfaceUvs.normal(i)).xy);
        float k = mat(IGCNormalIntensity);
        viewNormal = tangentToView(float3(n.x * k, n.y * k, (n.z - 1.0) * k + 1.0), i);
        base = sampleMap(albedo, VfxLitSurfaceUvs.albedo(i));
        float r = sampleMap(roughness, VfxLitSurfaceUvs.roughness(i)).x;
        rough = saturate(mat(IGCRoughnessIntensity) * saturate(mat(IGCRoughnessContrast) * (r - 0.5) + 0.5));
        metallic = sampleMap(metal, VfxLitSurfaceUvs.metal(i)).x;
        occlusion = sampleMap(ao, VfxLitSurfaceUvs.ao(i)).x;
        float2 glowUv = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? VfxLitSurfaceUvs.emissive2(i) : VfxLitSurfaceUvs.emissive(i);
        glow = sampleMap(emissiveMaskMap, glowUv).x;
    }

    /// The surface in @p color, glowing by @p glowing; its alpha @p alpha.
    [ForceInline] public VfxLitSurface surface(float3 color, float glowing, float alpha)
    {
        VfxLitSurface s;
        s.albedo = saturate(color);
        s.normal = viewNormal;
        s.roughness = rough;
        s.metal = saturate(metallic);
        s.ao = saturate(occlusion);
        s.emission = s.albedo * glowing;
        s.alpha = alpha;
        return s;
    }
};

/// `igc_actor_gbuff_lit_pbr_2sided_emissive_transparent`: the IGC PBR maps, cut where the albedo's
/// clip mask is half or under; the albedo's alpha by Alpha Brightness Global.
public struct VfxLitFrontIgc : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitIgcMaps m = VfxLitIgcMaps(i);
        portableClip(sampleMap(vfx::igcClipMaskMap, VfxLitSurfaceUvs.albedo(i)).x > 0.5 ? 1.0 : -1.0);
        return m.surface(m.base.rgb, m.glow * mat(IGCEmissiveMultiplier), m.base.a * mat(AlphaBrightnessGlobal));
    }
};

/// `igc_actor_gbuff_alpha_fresnel_blend_emissive_pbr`: the IGC PBR maps toward color - glow color
/// by a fresnel on the vertex normal (1 - its z, to alpha power), the glow toward IGC Emissive
/// Multiplier by it; alpha Alpha 1.
public struct VfxLitFrontIgcFresnel : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitIgcMaps m = VfxLitIgcMaps(i);
        float rim = powExp2(1.0 - VfxLitSurfaceLayout.vertexNormal(i).z, mat(AlphaPower));
        float edge = saturate(rim);
        float glowing = lerp(m.glow, mat(IGCEmissiveMultiplier) * rim, edge);
        return m.surface(lerp(m.base.rgb, mat(ColorGlowColor).rgb, edge), glowing, mat(Alpha1));
    }
};

/// The mesh's UV, doubled, distorted by the distortion map (through the probes' sampler) at
/// @p mapUv about its middle by UV Distortion Global Strength.
float2 vfxLitDistortedUv(Interpolants i)
{
    float2 d = sampleMapWith(vfx::distortionMap1, passSampler3, VfxLitSurfaceUvs.distortion(i)).xy;
    float2 uv = VfxLitSurfaceUvs.albedo(i);
    return float2(uv.x * 2.0 * (mat(UVDistortionGlobalStrength) * (d.x - 0.5) + 0.5),
                  uv.y * 2.0 * (mat(UVDistortionGlobalStrength) * (d.y - 0.5) + 0.5));
}

/// The soft edge's depth over which it fades in; past any gap at all, its hard cut.
public static const float kVfxLitSoftDistance = 0.33;
public static const float kVfxLitHardCut = asfloat(0x7F800000u); // formula: +infinity

/// `Ideation_Hawezar_actor_transparent_softAlpha_pbr`: the PBR maps on the distorted UV; the
/// albedo's alpha by the vertex alpha and Alpha Brightness Global, faded in over the scene's depth
/// (Alpha Soft To Hard Blend toward none) and cut behind it.
public struct VfxLitFrontSoftPbr : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitMaps m = VfxLitMaps(i, vfxLitDistortedUv(i));
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float soft = forward::softFade(gap, kVfxLitSoftDistance);
        VfxLitSurface s = m.surface(m.base.rgb, 1.0);
        s.alpha = ((((1.0 - soft) * mat(AlphaSoftToHardBlend) + soft) * i.color0().w) * m.base.a) *
                  mat(AlphaBrightnessGlobal) * saturate(gap * kVfxLitHardCut);
        return s;
    }
};

/// `prop_transparent_distort_pbr`: the albedo, normal, roughness and metal maps on the distorted
/// UV, the roughness's inverse its occlusion; the alpha map's red; no emission.
public struct VfxLitFrontDistortPbr : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float2 uv = vfxLitDistortedUv(i);
        float rough = sampleMap(roughness, uv).x;
        VfxLitSurface s;
        s.albedo = saturate(sampleMap(albedo, uv).rgb);
        s.normal = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
        s.roughness = saturate(rough);
        s.metal = saturate(sampleMap(metal, uv).x);
        s.ao = saturate(1.0 - rough);
        s.emission = 0.0;
        s.alpha = sampleMap(vfx::distortAlphaMap, uv).x;
        return s;
    }
};

/// Where the env shaders' fronts read their maps (env::OwnUvs): the albedo's, the world dye's
/// mask and the emissive map's, and the standard maps' own sets where StandardTextureUVType is
/// not 0.
public interface IVfxLitEnvUvs
{
    static env::OwnUvs uvs(Interpolants i);
}

/// A prop's three sets from TEXCOORD7 (PropLayoutAt7): the standard maps on the albedo's UV or
/// none.
public struct VfxLitEnvPropUvs : IVfxLitEnvUvs
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        env::OwnUvs u;
        u.maps = PropLayoutAt7.uvs(i);
        u.ao = u.normal = u.roughness = u.metal = float2(0.0, 0.0);
        return u;
    }
};

/// A scene's own sets on TEXCOORD7-10 (env::subUvs).
public struct VfxLitEnvSceneUvs : IVfxLitEnvUvs
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        return env::subUvs(i.texcoord7(), i.texcoord8(), i.texcoord9(), i.texcoord10());
    }
};

/// The env shaders' albedo map (@p base) world-dyed where Env World Dye Active says.
float3 vfxLitEnvColor(Interpolants i, env::OwnUvs uv, out float4 base)
{
    base = sampleMap(albedo, uv.maps.albedo);
    return env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
}

/// The env shaders' surface in @p color, the standard maps on @p uv's sets, the normal map's
/// slope by @p slope; @p alpha; no emission.
VfxLitSurface vfxLitEnvSurface(Interpolants i, env::OwnUvs uv, float3 color, float alpha, float slope = 1.0)
{
    float3 n = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
    VfxLitSurface s;
    s.albedo = saturate(color);
    s.normal = tangentToView(float3(n.xy * slope, n.z), i);
    s.roughness = saturate(sampleMap(roughness, uv.pick(uv.roughness)).x);
    s.metal = saturate(sampleMap(metal, uv.pick(uv.metal)).x);
    s.ao = saturate(sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x);
    s.emission = 0.0;
    s.alpha = alpha;
    return s;
}

/// `scene_fwd_trans_basic`: the env surface, unlit by any glow.
public struct VfxLitFrontEnv<U : IVfxLitEnvUvs> : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        env::OwnUvs uv = U.uvs(i);
        float4 base;
        float3 color = vfxLitEnvColor(i, uv, base);
        return vfxLitEnvSurface(i, uv, color, base.a);
    }
};

/// `prop_fwd_trans_basic`: the env surface dithered out by the vertex fade, the emissive map
/// glowing in the albedo, the alpha by Alpha Brightness Global.
public struct VfxLitFrontEnvFaded<U : IVfxLitEnvUvs> : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        env::OwnUvs uv = U.uvs(i);
        float4 base;
        float3 color = vfxLitEnvColor(i, uv, base);
        if (!fadeKept(i))
            discard;
        VfxLitSurface s = vfxLitEnvSurface(i, uv, color, mat(AlphaBrightnessGlobal) * base.a);
        s.emission = s.albedo * sampleMap(emissiveMaskMap, uv.maps.emissive).x;
        return s;
    }
};

/// `scene_fwd_trans_fresnelControl`: the env surface, its normal map's slope by Env Normal
/// Intensity, tinted toward Env Fresnel Color on its rim (Env Fresnel Power sharp, raised by Env
/// Fresnel Bias), where the alpha (by Alpha Scalar) thins as far as Env Fresnel Opacity lets it.
public struct VfxLitFrontEnvFresnel<U : IVfxLitEnvUvs> : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        env::OwnUvs uv = U.uvs(i);
        float4 base;
        float3 color = vfxLitEnvColor(i, uv, base);
        VfxLitSurface s = vfxLitEnvSurface(i, uv, color, 1.0, mat(EnvNormalIntensity));
        // The game normalizes the light's unit view direction once more.
        float facing = dot(normalize(normalize(-i.viewPosition())), normalize(s.normal));
        float rim = pow(1.0 - facing, mat(EnvFresnelPower)) * (1.0 - mat(EnvFresnelBias)) + mat(EnvFresnelBias);
        float alpha = saturate(mat(AlphaScalar) * base.a);
        s.albedo = saturate(lerp(color, mat(EnvFresnelColor).rgb, rim));
        s.alpha = lerp((1.0 - rim) * alpha, alpha, mat(EnvFresnelOpacity));
        return s;
    }
};

/// How far the blood transformation's dissolve reaches into its noise.
public static const float kVfxLitBloodDissolveScale = 100.0;

/// `bloodTransformation_hlsl`: the albedo by Color Intensity, glowing by Emissive; the normal map
/// under the detail one; a dielectric with no occlusion; the vertex's dissolve over the noise
/// (on its set, or its second where zSwitch UVsets Noise3 is 1, else none) its alpha.
public struct VfxLitFrontBlood : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float set = mat(ZSwitchUVsetsNoise3);
        float2 noiseUv = set == UvSet.First ? VfxLitSurfaceUvs.noise(i) :
                         (set == UvSet.Second ? VfxLitSurfaceUvs.noise2(i) : float2(0.0, 0.0));
        float noise = sampleMapWith(vfx::transformNoiseMap, passSampler3, noiseUv).x;
        float3 n = env::detailNormal(unpackNormal(sampleMap(vfx::normalMap, VfxLitSurfaceUvs.normal(i)).xy),
                                     unpackNormal(sampleMap(vfx::detailNormalMap, VfxLitSurfaceUvs.detail(i)).xy));
        VfxLitSurface s;
        s.albedo = saturate(sampleMap(albedo, VfxLitSurfaceUvs.albedo(i)).rgb * mat(ColorIntensity));
        s.normal = tangentToView(n, i);
        s.roughness = saturate(sampleMap(roughness, VfxLitSurfaceUvs.roughness(i)).x);
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = s.albedo * mat(Emissive);
        s.alpha = saturate(VfxLayout.dissolveAmount(i) * kVfxLitBloodDissolveScale * noise);
        return s;
    }
};

/// `X1_SpiritRealm_Tainted`: a black, fully rough dielectric on the vertex normal, which only
/// the lights' and probes' specular show; the albedo map's alpha.
public struct VfxLitFrontGhost : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitSurface s;
        s.albedo = 0.0;
        s.normal = VfxLitSurfaceLayout.vertexNormal(i);
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = 0.0;
        s.alpha = sampleMap(albedo, VfxLitSurfaceUvs.albedo(i)).a;
        return s;
    }
};

/// The animated colour's scale: the texture holds it tenfold.
public static const float kVfxLitAnimatedColorScale = 0.1;

/// `IGC_POP_VAT_fire`: the vertex animation's colour, by half its alpha, as a black body's glow
/// (by emissive multiplier) on a fully rough dielectric; the vertex normal.
public struct VfxLitFrontVatFire : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float4 color = VfxLitSurfaceLayout.animatedColor(i);
        VfxLitSurface s;
        s.alpha = clamp(color.w, 0.0, 1.0) * 0.5;
        s.albedo = saturate(color.rgb * kVfxLitAnimatedColorScale * s.alpha);
        s.normal = VfxLitSurfaceLayout.vertexNormal(i);
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = s.albedo * mat(EmissiveMultiplier);
        return s;
    }
};

/// `IGC_POP_VAT_fire_DOFSupport_Dithering`: the fire on every other pixel, in a checker.
public struct VfxLitFrontVatFireChecker : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float2 pixel = i.position().xy;
        portableClip(float((uint(pixel.x) + uint(pixel.y)) & 1u) < kCheckerOdd ? 1.0 : -1.0);
        return VfxLitFrontVatFire.surface(i);
    }
};

/// The spirit's veil scrolls by this a second; the vertex colour's red weighs it by this.
public static const float kVfxLitSpiritScroll = 0.1;
public static const float kVfxLitSpiritVertexWeight = 0.75;

/// @p v turned to the spirit's cylinder (Cylindrical UV Projection Direction): its axis is z,
/// y or x.
float3 vfxLitSpiritAxes(float3 v)
{
    float direction = mat(CylindricalUVProjectionDirection);
    return direction == CylinderAxis.Z ? v : direction == CylinderAxis.Y ? v.zxy : direction == CylinderAxis.X ? v.yzx : v;
}

/// `X1_SpiritRealm`: VfxLitFrontGhost's surface, its alpha the spirit's veil. The veil map is
/// wrapped around the bounds' axis, scrolling; the vertex colour's red, the albedo's alpha and
/// the ghost's soft depth weigh it; the dissolve noise (Alpha Dissolve Power Max) and the vertex
/// dissolve (Alpha Dissolve, Alpha Dissolve Harshness, faded by the second soft depth) eat it;
/// Spirit Alpha Min floors it.
public struct VfxLitFrontSpirit : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float3 P = i.viewPosition();
        float2 pixel = i.position().xy;
        float3 at = vfxLitSpiritAxes(VfxLitSurfaceLayout.objectPosition(i).xyz);
        float3 high = vfxLitSpiritAxes(actor::boundsMax().xyz), low = vfxLitSpiritAxes(actor::boundsMin().xyz);
        at = matOn(InvertCylindricalUVs) ? -at : at;
        float soft = matOn(UseAlpha2SoftDistance) ? forward::softFade(forward::depthGap(P.z, pixel), mat(Alpha2SoftDistance))
                                                      : 1.0;
        float scroll = scene::time() * kVfxLitSpiritScroll;
        float3 t = (at - low) / (high - low);
        float2 veilUv = float2(angleTurns(toSigned(t.y), toSigned(t.x)) + scroll, (scroll + 1.0) - t.z);
        float fade = matOn(InvertSoftAlpha2) ? 1.0 - soft : soft;

        float noise = sampleMapWith(vfx::dissolveMap, passSampler3, VfxLitSurfaceUvs.noise(i)).x;
        float veil = sampleMap(vfx::spiritVeilMap, veilUv).x;
        float dissolve = mat(AlphaDissolve) * VfxLayout.dissolveAmount(i) * fade;
        float eaten = (dissolve * (1.0 / mat(AlphaDissolveHarshness) + 1.0) - 1.0) +
                      saturate(powExp2(noise, mat(AlphaDissolvePowerMax)));
        float shown = i.color0().x * kVfxLitSpiritVertexWeight * (veil + VfxLitSurfaceLayout.veilOffset(i)) *
                      sampleMap(albedo, VfxLitSurfaceUvs.albedo(i)).a *
                      forward::softFade(forward::depthGap(P.z, pixel), mat(GhostSoftAlpha));
        float alpha = saturate(shown) * saturate(mat(AlphaDissolveHarshness) * eaten);

        VfxLitSurface s = VfxLitFrontGhost.surface(i);
        s.alpha = saturate(alpha * (1.0 - mat(SpiritAlphaMin)) + mat(SpiritAlphaMin));
        return s;
    }
};

/// The missing material's magenta, and how brightly it glows.
public static const float3 kVfxLitMagenta = float3(1.0, 0.0, 1.0);
public static const float kVfxLitMagentaGlow = 50.0;

/// `magenta`, the missing material: a glowing magenta, fully rough dielectric on the vertex
/// normal, opaque.
public struct VfxLitFrontMagenta : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxLitSurface s;
        s.albedo = kVfxLitMagenta;
        s.normal = VfxLitSurfaceLayout.vertexNormal(i);
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = kVfxLitMagenta * kVfxLitMagentaGlow;
        s.alpha = 1.0;
        return s;
    }
};

/// `lacuni_trapper_bola`: the albedo map tinted by Color Global Tint and Color Tint Intensity on
/// the faces' own normal, a fully rough dielectric, opaque.
public struct VfxLitFrontFlatTinted : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float3 P = i.viewPosition();
        VfxLitSurface s;
        s.albedo = saturate(sampleMap(albedo, VfxLitSurfaceUvs.albedo(i)).rgb * mat(ColorGlobalTint).rgb *
                            mat(ColorTintIntensity));
        s.normal = cross(ddyCoarse(P), ddxCoarse(P));
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = 0.0;
        s.alpha = 1.0;
        return s;
    }
};

/// How the surface is lit at view point @p P, unit normal @p N turned to the eye.
public interface IVfxLitLight
{
    static float3 shade(VfxLitSurface s, float3 P, float3 N);
}

/// The family's light: under the surface's occlusion, the dimming lights capping it; the
/// dielectric's specular colour pixellight's 4%.
public struct VfxLitOccluded : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return actorlight::shade(px, s.ao, s.emission, passSampler3);
    }
};

/// VfxLitOccluded with the dielectric's specular colour of Specular Reflectance.
public struct VfxLitOccludedReflectance : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = actorlight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness,
                                                 saturate(mat(SpecularReflectance)));
        return actorlight::shade(px, s.ao, s.emission, passSampler3);
    }
};

/// The light of a surface with no occlusion map: the dimming lights alone weigh the lights and
/// reflections; the dielectric's specular colour pixellight's 4%.
public struct VfxLitDimmed : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return actorlight::shadeDimmed(px, s.emission, passSampler3);
    }
};

/// VfxLitOccluded for a surface without emission (shadeUnlit's order).
public struct VfxLitOccludedUnlit : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return actorlight::shadeUnlit(px, s.ao, passSampler3);
    }
};

/// The spirit realm's light: pixellight's own, with neither occlusion nor dimming lights.
public struct VfxLitOpen : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return pixellight::shade(px, s.emission, passSampler3);
    }
};

/// Surface @p s at @p i, its normal turned by @p F, lit by @p L, then fogged with the volumes.
float3 vfxLitColor<F : IVfxLitFacing, L : IVfxLitLight>(VfxLitSurface s, Interpolants i)
{
    float3 P = i.viewPosition();
    float3 lit = L.shade(s, P, F.turn(normalize(s.normal), i));
    // The fog volumes' far depth shares the exposure's sampler.
    return forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                  exposureSampler);
}

/// The lit transparent surface of front @p S, its normal turned by @p F, lit by @p L.
public struct VfxActorTransparent<S : IVfxLitFront, F : IVfxLitFacing, L : IVfxLitLight> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        VfxLitSurface s = S.surface(i);
        return float4(vfxLitColor<F, L>(s, i), s.alpha);
    }
};

/// VfxActorTransparent with its glow beside it: the emission, scaled by the frame's, at the alpha
/// (roots/vfx/forward_glow_ps.slang).
public struct VfxActorTransparentGlow<S : IVfxLitFront, F : IVfxLitFacing, L : IVfxLitLight> : IVfxForwardGlowGraph
{
    public static D4ForwardGlow evaluate(Interpolants i)
    {
        VfxLitSurface s = S.surface(i);
        D4ForwardGlow o;
        o.color = float4(vfxLitColor<F, L>(s, i), s.alpha);
        o.glow = float4(s.emission * scene::emissionScale(), s.alpha);
        return o;
    }
};
