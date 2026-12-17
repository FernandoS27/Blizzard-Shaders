// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' surfaces beyond the standard one: the world-dyed surface on
// other UV sets with light passing through, glass, and the variants that
// differ from `scene_def_gbuff_basic` in a node or two.

#include "prelude.slangh"
__include "graphs/env/layered/two_dir";
__include "graphs/env/prop/va_sub";

namespace diablo4::env
{
/// The gem fresnel's faint glow toward the top.
static const float kGemFresnelGlow = 0.020000001;

/// The world-dyed colour, brightened, with Helltide's desaturation.
float3 physicalTranslucencyColor(Interpolants i, Uvs maps)
{
    float3 world = worldPosition(i);
    float3 worldNormal = viewToWorld(i.viewNormal());
    float3 base = sampleMap(albedo, maps.albedo).rgb;
    float3 dyed = worldDyed(base, world, worldNormal, maps.dyeMask);
    float3 color = saturate((matOn(EnvWorldDyeActive) ? dyed : base) * mat(EnvAlbedoBrightness));
    return helltideDesaturate(color);
}

/// Glass's maps on five interpolants: sceneOwnUvs on the first three, the glow and
/// the dye's mask on the fourth, the roughness on the fifth.
OwnUvs glassUvs(float4 set0, float4 set1, float4 set2, float4 set3, float4 set4)
{
    OwnUvs u = sceneOwnUvs(set0, set1, set2);
    split(set3, u.maps.emissive, u.maps.dyeMask);
    u.roughness = set4.xy;
    return u;
}

/// Glass's shares of a texel: the glass map raised to a power the emissive
/// multipliers set, its fresnel, and the albedo it is mixed with. With
/// StandardTextureUVType set, each map takes a UV set of its own.
struct Glass
{
    float4 base;     ///< the albedo map
    float3 normal;   ///< tangent space
    float exponent;  ///< (EmissiveMultiplierSun + 2) + EmissiveMultiplier
    float glass;     ///< how much of the texel is glass
    float fresnel;
};

Glass glass(Interpolants i, OwnUvs uv)
{
    Glass texel;
    texel.base = sampleMap(albedo, uv.maps.albedo);
    texel.normal = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
    float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(tangentToView(texel.normal, i)));
    float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
    texel.fresnel = saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
    texel.exponent = (mat(EmissiveMultiplierSun) + 2.0) + mat(EmissiveMultiplier);
    texel.glass = saturate(powExp2(sampleMap(glassMap, uv.maps.albedo).x, texel.exponent));
    return texel;
}

/// The sun's glint on glass facing away from it, as strong as the sun.
static const float kGlintSunScale = 0.01;
static const float kGlintStrength = 0.1;
static const float kGlintPower = 10.0;

float sunGlint(float3 viewNormal)
{
    return saturate(saturate(scene::sunStrength() * kGlintSunScale) * kGlintStrength *
                    powExp2(1.0 - dot(scene::sunDirection(), viewNormal), kGlintPower));
}

/// Glass passes light where it outshines its rim, dithered between 3/8 and 5/8;
/// RT1.w stays 0.
static const float kPassDitherScale = 0.25;
static const float kPassDitherBias = 0.375;

float4 glassLight(Glass texel, Interpolants i)
{
    float4 packed = float4(0.0, 0.0, 0.0, 0.0);
    if (saturate(texel.glass * (1.0 - texel.fresnel) - mat(EmissiveMultiplier)) >=
        ditherNoise(i.position().xy) * kPassDitherScale + kPassDitherBias)
        packed = clearLight((texel.glass * texel.base.a) * mat(TranslucencyColor).xyz);
    return packed;
}

/// The height at @p uv, its gradients those of the unshifted UV.
float pomHeight(float2 uv, float2 dx, float2 dy) { return albedo.SampleGrad(pomSampler, uv, dx, dy).a; }

/// Keeps the parallax hit's denominator and the shadow's start off zero.
static const float kPomEpsilon = 0.001;
/// EnvPomShadowPenumbra is in hundredths.
static const float kPenumbraScale = 0.01;

/// The game's cap on the parallax's samples, and the most the steps clamp to.
static const float kPomSampleCap = 10.0;
static const float kPomMostSteps = 32.0;

/// The parallax's steps along a tangent-space ray whose cosine with the
/// normal is @p cosine: from EnvPomMaxSamples facing it to EnvPomMinSamples
/// along it, both clamped to [1, 32] (after the game's cap of 10).
int pomSteps(float cosine)
{
    float most = clamp(min(mat(EnvPomMaxSamples), kPomSampleCap), 1.0, kPomMostSteps);
    float least = clamp(min(mat(EnvPomMinSamples), kPomSampleCap), 1.0, kPomMostSteps);
    return min(max(int(floor(cosine * (least - most) + most)), 1), 32);
}

/// Row 48's z [inferred: the world height the gems' directional glow is
/// measured from; writer not traced].
float gemBaseHeight() { return scene::vfxEyePosition().z; }

/// The gems' fresnels on the vertex normal (both sides where FresnelDoubleSided).
struct GemFresnel
{
    float env;    ///< EnvFresnelPower and Slope: the glow's and roughness's blend
    float bonus;  ///< FresnelPower and Slope, inverted where FresnelInverse
};

GemFresnel gemFresnel(Interpolants i)
{
    float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
    float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
    float rim = log2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided);
    GemFresnel fresnel;
    fresnel.env = saturate(exp2(rim * mat(EnvFresnelPower)) * mat(EnvFresnelSlope));
    float bonus = saturate(exp2(rim * mat(FresnelPower)) * mat(FresnelSlope));
    fresnel.bonus = invertBy(bonus, asSwitch(mat(FresnelInverse)));
    return fresnel;
}
} // namespace diablo4::env

/// The glass programs' maps on TEXCOORD7-11 (env::glassUvs).
public struct GlassLayout
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        return env::glassUvs(i.texcoord7(), i.texcoord8(), i.texcoord9(), i.texcoord10(), i.texcoord11());
    }
};

/// The parallax's and the gem's sets: the detail map and the normal map, the
/// highlight's mask and the roughness.
public struct GemUvs
{
    public float2 detail, normal, mask, roughness;

    public __init(Interpolants i)
    {
        split(i.texcoord7(), detail, normal);
        split(i.texcoord8(), mask, roughness);
    }
};

/// `scene_def_gbuff_PhysicalTranslucency`: EnvWorldDyeHsv's surface on other
/// UV sets, its dithered glow optionally divided by the exposure, and light
/// passing through coloured by the map or the colour before its HSV shift.
public struct EnvPhysicalTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::TranslucentUvs at = PropTranslucentLayout.uvs(i);
        float4 base = sampleMap(albedo, at.maps.albedo);
        float3 color = env::physicalTranslucencyColor(i, at.maps);
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        color = lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask)));

        float2 uv = at.maps.standard();
        float2 aoUv = at.maps.occlusion(uv);

        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);
        float glow = threshold <= 0.0 ? kGlowFloor : 0.0;

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, aoUv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = matOn(ENVEmissiveExposureCompensation) ? unexposed(glow) : glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        env::TranslucentUvs at = PropTranslucentLayout.uvs(i);
        Surface unshifted = s;
        unshifted.albedo = env::physicalTranslucencyColor(i, at.maps);
        return env::layered2Translucency(unshifted, at.translucency);
    }
};

/// `scene_def_gbuff_glass`: the world-dyed albedo where the glass map is clear,
/// the translucency colour where it is glass, both glowing at the rim and in a
/// glint facing away from the sun; glass dithered in passes light through.
public struct EnvGlass : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = GlassLayout.uvs(i);
        env::Glass texel = env::glass(i, uv);
        float baseAlpha = texel.base.a;
        float3 color = env::dyedAlbedo(texel.base.rgb, uv.maps.dyeMask, i);

        float3 tint = mat(TranslucencyColor).xyz;
        float3 lit = saturate(tint * texel.exponent * color) * (texel.glass * baseAlpha);
        float3 through = (texel.glass * (1.0 - baseAlpha)) * tint;
        float3 clear = ((1.0 - texel.glass) * baseAlpha) * color;
        color = float3((lit.x + through.x) + clear.x, (clear.y + through.y) + lit.y, (clear.z + through.z) + lit.z);
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float3 viewNormal = tangentToView(texel.normal, i);
        float glint = env::sunGlint(viewNormal);
        float rim = (1.0 - texel.fresnel) * mat(EmissiveMultiplier);
        float glow = texel.glass * mat(EmissiveMultiplier) * (glint * mat(EmissiveMultiplierSun) + rim) *
                     sampleMap(emissiveMaskMap, uv.maps.emissive).x;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, uv.pick(uv.roughness)).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv.pick(uv.metal)).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = texel.normal;
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(saturate(rim - 1.0) + baseAlpha);
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        return env::glassLight(env::glass(i, GlassLayout.uvs(i)), i);
    }
};

/// `scene_def_gbuff_parallaxocclusion`: the world-dyed surface on UVs stepped
/// through the albedo's alpha as a height map, shadowed by marching the
/// height from there towards a fixed light; no glow.
public struct EnvParallaxOcclusion : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs at = VaSubLayout.uvs(i);
        float2 uv0 = at.maps.albedo, dx = ddxCoarse(uv0), dy = ddyCoarse(uv0);
        float height = mat(EnvPomHeight);

        float3 geomNormal = i.viewNormal(), tanView = tangentView(-i.viewPosition(), i);
        float3 ray = float3(tanView.x, -tanView.y, tanView.z);
        float invLen = rsqrt(dot(ray, ray));
        float rayZ = ray.z * invLen;
        float2 offset = ray.xy * height * invLen * (sqrt(1.0 - rayZ * rayZ) / rayZ);

        int steps = env::pomSteps(abs(geomNormal.z));
        float stepHeight = 1.0 / float(steps);
        float2 step = stepHeight * offset;
        float2 uv = uv0;
        float layer = 1.0, previous = 1.0, sampled = 1.0;
        for (int k = 0; k < steps; k++)
        {
            uv -= step;
            sampled = env::pomHeight(uv, dx, dy);
            layer -= stepHeight;
            if (sampled > layer)
                break;
            previous = sampled;
        }
        float above = layer + stepHeight;
        float after = layer - sampled, before = above - previous;
        float hit = (before * layer - after * above) / ((before + env::kPomEpsilon) - after);
        float2 shifted = uv0 - (1.0 - hit) * offset;

        // The self-shadow towards a light fixed at (1, 1, 1) in the world.
        float3 light = viewToTangent(mul((float3x3)scene::view(), float3(0.5, 0.5, 0.5)), i);
        float shadow;
        if (light.z < 0.0)
            shadow = 0.0;
        else
        {
            float3 toLight = float3(light.x, -light.y, light.z);
            float lightInvLen = rsqrt(dot(toLight, toLight));
            float lightZ = light.z * lightInvLen;
            int lightSteps = env::pomSteps(abs(lightZ));
            float lightStep = 1.0 / float(lightSteps);
            float2 march = toLight.xy * height * lightInvLen * (sqrt(1.0 - lightZ * lightZ) / lightZ) * lightStep;
            float penumbra = mat(EnvPomShadowPenumbra) * env::kPenumbraScale;
            float level = env::pomHeight(shifted, dx, dy) + env::kPomEpsilon;
            float2 at = shifted;
            shadow = 1.0;
            for (int j = 0; j < lightSteps; j++)
            {
                at += march;
                float marchedHeight = env::pomHeight(at, dx, dy);
                level += lightStep;
                if (level < marchedHeight)
                {
                    float depth = (1.0 - float(j) / float(lightSteps)) * (marchedHeight - level);
                    shadow = min(shadow, penumbra * ((1.0 - depth) / depth));
                }
            }
        }
        shadow = saturate((1.0 - mat(EnvPomShadowOpacity)) + shadow);

        bool standard = mat(StandardTextureUVType) == UvSet.First;
        float3 base = sampleMap(albedo, shifted).rgb;
        float3 color = env::dyedAlbedo(base, at.maps.dyeMask, i) * shadow;
        float3 hsv = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                           mat(HSVSaturation), mat(HSVValue)));
        float mask = lerp(1.0, sampleMap(albedo, uv0).a, mat(UseAlphaColorAsHSVMask));

        Surface s;
        s.albedo = lerp(color, hsv, mask);
        s.roughness = sampleMap(roughness, standard ? shifted : at.roughness).x;
        s.metal = sampleMap(metal, standard ? shifted : at.metal).x;
        s.ao = sampleMap(ao, at.maps.occlusion(standard ? shifted : at.ao)).x;
        s.normal = unpackNormal(sampleMap(normal, standard ? shifted : at.normal).xy);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};

/// `prop_def_gbuff_gem`, `scene_def_gbuff_gem`: a faceted surface (the detail
/// map, pushed by BumpHeight along the view, over the normal map, quantized)
/// coloured by its facets' fresnel, its glow between inner and outer by the
/// vertex fresnel, a highlight where the half vector to the sun meets the
/// normal, and light passing through in the ice's colours.
public struct EnvGem : IViewTranslucentGraph
{
    /// How far BumpHeight pushes the detail map along the view.
    static const float kBumpScale = 0.05;
    /// The highlight widens from 20 units away to 10 nearer.
    static const float kNearStart = -20.0;
    static const float kNearRamp = -0.1;
    /// EnvHighlightSize's tenth over 0.9.
    static const float kHighlightSizeScale = 0.1;
    static const float kHighlightSizeBase = 0.9;
    /// The mask's contrast curve, its upper and lower halves.
    static const float kCurveHighBase = 7.000001;
    static const float kCurveHighSlope = 6.000001;
    static const float kCurveLowSlope = 1.5;
    static const float kCurveLowBase = 0.25;
    /// 64/255, the G-buffer's quarter byte above the specular's low five bits.
    static const float kSpecularQuarter = 0.2509804;

    public static Surface evaluate(Interpolants i)
    {
        GemUvs uv = GemUvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float3 tanView = tangentView(-viewPos, i);
        float invLen = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(((tanView.x * kBumpScale) * bump) * invLen + uv.detail.x,
                               uv.detail.y - ((bump * kBumpScale) * tanView.y) * invLen);
        float3 detailN = unpackNormal(sampleMap(env::gemDetailMap, uvBump).xy), baseN = unpackNormal(sampleMap(normal, uv.normal).xy);
        float strength = mat(NormalIntensityDetailMap1);
        float3 sum = float3(baseN.x + detailN.x * strength, baseN.y + detailN.y * strength,
                            ((detailN.z - 1.0) * strength + 1.0) + baseN.z);
        float3 facet = floor(sum * mat(QuantizeValue)) / mat(QuantizeValue);
        float3 viewNormal = tangentToView(sum, i);

        float3 viewDir = normalize(-viewPos);
        float nDotV = dot(normalize(viewDir), normalize(tangentToView(facet, i)));
        float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
        float facetFresnel =
            saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
        env::GemFresnel fresnel = env::gemFresnel(i);

        // The highlight: where the half vector to the sun meets the normal, wider up close.
        float near = saturate((kNearStart - viewPos.z) * kNearRamp);
        float wider = smoothCurve(near) * (mat(EnvHighlightSizeMultiplierWhenClose) - 1.0) + 1.0;
        float size = saturate(mad(mat(EnvHighlightSize) * wider, kHighlightSizeScale, kHighlightSizeBase));
        float highlight = abs(dot(normalize(scene::sunDirection() + viewDir), geomNormal)) < size ? 0.0 : 1.0;
        float sun = saturate(scene::sunStrength() * 0.5 - 1.0);
        float sunFade = (smoothCurve(sun) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0;
        float mask = sampleMap(env::gemMaskMap, uv.mask).x;
        float curve = mask >= 0.5 ? (toSigned(mask) / (kCurveHighBase - mask * kCurveHighSlope)) * 0.5 + 0.5
                                  : ((mask * 2.0) / (mask * kCurveLowSlope + kCurveLowBase)) * 0.5;
        float shine = mat(EnvHighlightMultiplier) * highlight;

        float3 gem = saturate((mat(GemTranslucencyColor).xyz * facetFresnel +
                               (facetFresnel * env::kGemFresnelGlow) * (1.0 - saturate(0.5 - viewNormal.y * 0.5))) + mat(GemColor).xyz);
        float glow = (lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), mask * mat(EnvEmissiveMaskPower) + fresnel.env) + shine) +
                     mat(EnvBonusFresnelMult) * (fresnel.bonus < mat(EnvBonusFresnelSize) ? 0.0 : 1.0);
        float rough = matOn(GemUseRoughnessTexture) ? sampleMap(roughness, uv.roughness).x * mat(GemRoughnessMult)
                                                         : mat(GemRoughnessMult);

        Surface s;
        s.albedo = lerp(gem, scene::sunColor(), ((curve * mat(EnvHighlightAlpha)) * sunFade) * saturate(shine));
        s.roughness = rough * saturate(lerp(mat(EnvRoughnessModifierInner), mat(EnvRoughnessModifierOutter), fresnel.env));
        s.metal = gbuffer::byteLow5(mat(GemSpecularReflectance)) + kSpecularQuarter;
        s.ao = 1.0;
        s.normal = viewNormal;
        s.emission = inverseExposure() * glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }

    /// The ice's colour, inner to outer by the vertex fresnel and the height
    /// over the base (in the bounds' height), lifted by its base.
    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 row = scene::inverseView()[2];
        float3 viewPos = i.viewPosition();
        float above = ((row.w - env::gemBaseHeight()) + mad(row.z, viewPos.z, mad(row.y, viewPos.y, row.x * viewPos.x))) / actor::boundsMax().z;
        float toOuter = mat(EnvDirectionalEmissive) * clamp(above + 0.5, 0.0, 1.0) + env::gemFresnel(i).env;
        return env::clearLight(saturate(lerp(mat(EnvIceTranslucencyColorInner).xyz, mat(EnvIceTranslucencyColorOutter).xyz, toOuter) +
                                     mat(EnvIceTranslucencyBase)));
    }
};
