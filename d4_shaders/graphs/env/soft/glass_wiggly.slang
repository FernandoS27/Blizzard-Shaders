// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gsoft_glass_wigglyHighlight` and the heroes' `hero_opaque_gsoft_glass_wigglyHighlight`:
// the simple glass (EnvGlassSimple's surface) with a highlight where the half vector to the sun,
// swung by a wiggle, meets the vertex normal, and a bonus rim; over the G-buffer by EnvAlpha
// towards 1 by the metal map, then the highlight's alpha and the rim's.

#include "prelude.slangh"
__include "graphs/env/scene/glass_simple";

namespace diablo4::soft
{
/// The highlight's wiggle: a cosine at ten times its clock and a sine at five, scaled by
/// EnvHighlightOffset in hundredths (by four).
static const float kWiggleFast = 10.0;
static const float kWiggleSlow = 5.0;
static const float kWiggleOffsetScale = 0.04;

/// The wiggly highlight: where the half vector to the sun, swung by EnvHighlightAngleOffset
/// (wider up close) and the wiggle, meets the vertex normal, and how much its colour shows.
struct WigglyHighlight
{
    float shine;  ///< EnvHighlightMultiplier where it lies, else 0
    float alpha;  ///< EnvHighlightAlpha, faded by the sun's strength

    __init(Interpolants i)
    {
        float3 viewPos = i.viewPosition();
        float clock = scene::time() * mat(EnvHighlightSpeed);
        float wiggle = sin(clock * kWiggleSlow) + cos(clock * kWiggleFast);
        float near = smoothCurve(saturate((EnvGem.kNearStart - viewPos.z) * EnvGem.kNearRamp));
        float swing = mat(EnvHighlightAngleOffset) * ((mat(EnvHighlightAngleOffsetMultiplierWhenClose) - 1.0) * near + 1.0) +
                      (mat(EnvHighlightOffset) * kWiggleOffsetScale) * wiggle;
        float3 sun = scene::sunDirection();
        float3 halfway = normalize((sun + normalize(-viewPos)) - sun * swing);
        float wider = (mat(EnvHighlightSizeMultiplierWhenClose) - 1.0) * near + 1.0;
        float size = saturate(mad(mat(EnvHighlightSize) * wider, EnvGem.kHighlightSizeScale, EnvGem.kHighlightSizeBase));
        shine = mat(EnvHighlightMultiplier) * (abs(dot(halfway, i.viewNormal())) < size ? 0.0 : 1.0);
        float strength = saturate(scene::sunStrength() * 0.5 - 1.0);
        alpha = mat(EnvHighlightAlpha) * ((smoothCurve(strength) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0);
    }
};
} // namespace diablo4::soft

/// Where a wiggly glass's sets sit: GlassLayout's five, then the flicker's phase.
public interface ISoftGlassLayout
{
    static env::OwnUvs uvs(Interpolants i);
    static float flickerPhase(Interpolants i);
}

/// The props': GlassLayout's sets from TEXCOORD7, the phase on TEXCOORD12.
public struct SoftGlassPropLayout : ISoftGlassLayout
{
    public static env::OwnUvs uvs(Interpolants i) { return GlassLayout.uvs(i); }
    public static float flickerPhase(Interpolants i) { return GlassSimpleLayout.flickerPhase(i); }
};

/// The heroes': after the object position and uv0, from TEXCOORD9, the occlusion's second
/// and third sets swapped; the phase on TEXCOORD14.
public struct SoftGlassHeroLayout : ISoftGlassLayout
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        env::OwnUvs u = env::glassUvs(i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord13());
        float2 second = u.maps.aoSecond;
        u.maps.aoSecond = u.maps.aoThird;
        u.maps.aoThird = second;
        return u;
    }
    public static float flickerPhase(Interpolants i) { return i.texcoord14().x; }
};

/// What the glass's coverage becomes: the props keep it, the heroes' druid form cuts it.
public interface ISoftGlassForm
{
    static float alpha(float alpha, Interpolants i);
}

public struct SoftGlassFormNone : ISoftGlassForm
{
    public static float alpha(float alpha, Interpolants i) { return alpha; }
};

/// "Override Druid Form" as HeroDissolveDruid lays it, its ramp in slot 159 and its noise in
/// 160: shown, hidden, or dissolved along the bounds' height; under a quarter is cut.
public struct SoftGlassFormDruid : ISoftGlassForm
{
    public static float alpha(float alpha, Interpolants i)
    {
        float form = actor::druidForm(actor::shapeshiftRampMap, actor::shapeshiftNoiseMap, i);
        float shown = saturate(form * alpha);
        portableClip(shown - kAlphaCutoff);
        return shown;
    }
};

/// RT2.y packs the glass's share of the specular reflectance under the metal; the normal is
/// scaled by EnvNormalIntensity; the emission is the flicker and the glass's glow over the
/// exposure, the highlight and the bonus rim added, all over the exposure again.
public struct EnvSoftGlassWiggly<L : ISoftGlassLayout, D : ISoftGlassForm> : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = L.uvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float m = sampleMap(metal, uv.pick(uv.metal)).x;
        float glass = env::glassSimple(uv);
        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        float flicker = matOn(EnvStaticUseFlicker) ? env::flicker(L.flickerPhase(i)) : 0.0;
        soft::WigglyHighlight highlight = soft::WigglyHighlight(i);
        float bonus = env::gemFresnel(i).bonus < mat(EnvBonusFresnelSize) ? 0.0 : 1.0;
        float lit = saturate(highlight.shine);

        float k = mat(EnvNormalIntensity);
        float3 n = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        n = float3(n.x * k, n.y * k, (n.z - 1.0) * k + 1.0);
        float4 tangent = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), tangent.xyz) * tangent.w;
        float spec = (mat(SpecularReflectance) - 0.5) * glass + 0.5;
        float glow = flicker * (1.0 - m) + (mat(EmissiveMultiplier) * glass) * sampleMap(emissiveMaskMap, uv.maps.emissive).x;
        float cover = (1.0 - mat(EnvAlpha)) * m + mat(EnvAlpha);

        Surface s;
        s.albedo = lerp(lerp(color, mat(EmissiveColor).xyz, glass), scene::sunColor(), lit);
        s.roughness = sampleMap(roughness, uv.pick(uv.roughness)).x;
        s.metal = gbuffer::encodeMetalOver(m, spec);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = mul(n, float3x3(tangent.xyz, bitangent, i.viewNormal()));
        s.emission = inverseExposure() * ((inverseExposure() * glow + highlight.shine) + mat(EnvBonusFresnelMult) * bonus);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = D.alpha(lerp(lerp(cover, highlight.alpha, lit), mat(EnvBonusFresnelAlpha), bonus), i);
        return s;
    }
};
