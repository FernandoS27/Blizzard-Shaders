// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' surfaces beyond the standard one: the world-dyed surface on
// other UV sets with light passing through, glass, and the variants that
// differ from `scene_def_gbuff_basic` in a node or two.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The world-dyed colour, brightened, with Helltide's desaturation; the albedo
/// on the third and fourth UVs, the dye's mask on TEXCOORD9.
float3 physicalTranslucencyColor(Interpolants i)
{
    float3 world = mul(scene::inverseView(), float4(i.viewPosition(), 1.0)).xyz;
    float3 worldNormal = mul((float3x3)scene::inverseView(), i.viewNormal());
    float3 base = sampleMap(albedo, i.texcoord7().zw).rgb;
    float3 dyed = worldDyed(base, world, worldNormal, i.texcoord9().xy);
    float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base) * mat(EnvAlbedoBrightness));
    return helltideDesaturate(color);
}

/// The targets' w for light passing through glass and gems: @p tint (gamma
/// 2.2) in four bits each of RT0.w and RT3.w over fixed low bits, its green in
/// RT2.w; RT1.w 0.
float4 clearLight(float3 tint)
{
    return gbuffer::translucencyLanesLit(tint);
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

Glass glass(Interpolants i)
{
    bool standard = mat(StandardTextureUVType) == UvSet.First;
    float2 uv = i.texcoord8().xy;
    Glass texel;
    texel.base = sampleMap(albedo, uv);
    texel.normal = unpackNormal(sampleMap(normal, standard ? uv : i.texcoord9().zw).xy);
    float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(tangentToView(texel.normal, i)));
    float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
    texel.fresnel = saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
    texel.exponent = (mat(EmissiveMultiplierSun) + 2.0) + mat(EmissiveMultiplier);
    texel.glass = saturate(powExp2(sampleMap(tex108, uv).x, texel.exponent));
    return texel;
}

/// The height at @p uv, its gradients those of the unshifted UV.
float pomHeight(float2 uv, float2 dx, float2 dy) { return albedo.SampleGrad(pomSampler, uv, dx, dy).a; }

/// The parallax's steps along a tangent-space ray whose cosine with the
/// normal is @p cosine: from EnvPomMaxSamples facing it to EnvPomMinSamples
/// along it, both clamped to [1, 32] (after the game's cap of 10).
int pomSteps(float cosine)
{
    float most = clamp(min(mat(EnvPomMaxSamples), 10.0), 1.0, 32.0);
    float least = clamp(min(mat(EnvPomMinSamples), 10.0), 1.0, 32.0);
    return min(max(int(floor(cosine * (least - most) + most)), 1), 32);
}

/// Row 48's z [inferred: the world height the gems' directional glow is
/// measured from; writer not traced].
float gemBaseHeight() { return gStatic[48].z; }

/// The gems' fresnels on the vertex normal (both sides where FresnelDoubleSided).
struct GemFresnel
{
    float env;    ///< EnvFresnelPower and Slope: the glow's and roughness's blend
    float bonus;  ///< FresnelPower and Slope, inverted where FresnelInverse
};

GemFresnel gemFresnel(Interpolants i)
{
    float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
    float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
    float rim = log2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided);
    GemFresnel fresnel;
    fresnel.env = saturate(exp2(rim * mat(EnvFresnelPower)) * mat(EnvFresnelSlope));
    float bonus = saturate(exp2(rim * mat(FresnelPower)) * mat(FresnelSlope));
    fresnel.bonus = invertBy(bonus, asSwitch(mat(FresnelInverse)));
    return fresnel;
}
} // namespace diablo4::env

/// `scene_def_gbuff_PhysicalTranslucency`: EnvWorldDyeHsv's surface on other
/// UV sets, its dithered glow optionally divided by the exposure, and light
/// passing through coloured by the map or the colour before its HSV shift.
public struct EnvPhysicalTranslucency : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.zw);
        float3 color = env::physicalTranslucencyColor(i);
        float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        color = lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask)));

        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.zw : float2(0.0, 0.0);
        float2 aoUv = uv;
        if (mat(OverrideAOUVSet) == AoUvSet.Third)
            aoUv = uv23.zw;
        else if (mat(OverrideAOUVSet) == AoUvSet.Second)
            aoUv = uv23.xy;

        float threshold = ditherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);
        float roughnessLerp = mat(EnvRoughnessLerp) * 2.0;
        float glow = threshold <= 0.0 ? kGlowFloor : 0.0;

        Surface s;
        s.albedo = color;
        s.roughness = lerp(sampleMap(roughness, uv).x * saturate(roughnessLerp), 1.0, saturate(roughnessLerp - 1.0));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, aoUv).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? env::unexposed(glow) : glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }

    public static float4 translucency(Surface s, Interpolants i)
    {
        Surface unshifted = s;
        unshifted.albedo = env::physicalTranslucencyColor(i);
        return env::layered2Translucency(unshifted, i.texcoord7().xy);
    }
};

/// `scene_def_gbuff_glass`: the world-dyed albedo where the glass map is clear,
/// the translucency colour where it is glass, both glowing at the rim and in a
/// glint facing away from the sun; glass dithered in passes light through.
public struct EnvGlass : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        bool standard = mat(StandardTextureUVType) == UvSet.First;
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        env::Glass texel = env::glass(i);
        float baseAlpha = texel.base.a;
        float3 dyed = env::worldDyed(texel.base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord10().zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : texel.base.rgb;

        float3 tint = mat(TranslucencyColor).xyz;
        float3 lit = saturate(tint * texel.exponent * color) * (texel.glass * baseAlpha);
        float3 through = (texel.glass * (1.0 - baseAlpha)) * tint;
        float3 clear = ((1.0 - texel.glass) * baseAlpha) * color;
        color = float3((lit.x + through.x) + clear.x, (clear.y + through.y) + lit.y, (clear.z + through.z) + lit.z);
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float3 viewNormal = tangentToView(texel.normal, i);
        float glint = saturate(saturate(scene::sunStrength() * 0.00999999978) * 0.100000001 *
                               powExp2(1.0 - dot(scene::sunDirection(), viewNormal), 10.0));
        float rim = (1.0 - texel.fresnel) * mat(EmissiveMultiplier);
        float glow = texel.glass * mat(EmissiveMultiplier) * (glint * mat(EmissiveMultiplierSun) + rim) *
                     sampleMap(tex86, i.texcoord10().xy).x;
        float threshold = ditherThreshold(i.position().xy);

        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(sampleMap(roughness, standard ? uv23.xy : i.texcoord11().xy).x,
                                      mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, standard ? uv23.xy : uv01.xy).x);
        s.ao = sampleMap(ao, env::occlusionUv(standard ? uv23.xy : uv01.zw, uv23.zw, i.texcoord9().xy)).x;
        s.normal = texel.normal;
        s.emission = ditheredGlow(glow, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(saturate(rim - 1.0) + baseAlpha);
        return s;
    }

    /// Light passes where the glass outshines its rim, dithered; RT1.w stays 0.
    public static float4 translucency(Surface s, Interpolants i)
    {
        env::Glass texel = env::glass(i);
        float4 packed = float4(0.0, 0.0, 0.0, 0.0);
        if (saturate(texel.glass * (1.0 - texel.fresnel) - mat(EmissiveMultiplier)) >=
            ditherNoise(i.position().xy) * 0.25 + 0.375)
            packed = env::clearLight((texel.glass * texel.base.a) * mat(TranslucencyColor).xyz);
        return packed;
    }
};

#ifndef D4_S_pomSampler
#define D4_S_pomSampler s0
#endif
/// The sampler the parallax steps read the height (the albedo's alpha) with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_pomSampler, 2)]]
#endif
SamplerState pomSampler : register(D4_S_pomSampler);

/// `scene_def_gbuff_parallaxocclusion`: the world-dyed surface on UVs stepped
/// through the albedo's alpha as a height map, shadowed by marching the
/// height from there towards a fixed light; no glow.
public struct EnvParallaxOcclusion : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float2 uv0 = uv01.zw, dx = ddxCoarse(uv0), dy = ddyCoarse(uv0);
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
        float hit = (before * layer - after * above) / ((before + 0.00100000005) - after);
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
            float penumbra = mat(EnvPomShadowPenumbra) * 0.00999999978;
            float level = env::pomHeight(shifted, dx, dy) + 0.00100000005;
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
        float3 dyed = env::worldDyed(base, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord10().xy);
        float3 color = (mat(EnvWorldDyeActive) > 0.5 ? dyed : base) * shadow;
        float3 hsv = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                           mat(HSVSaturation), mat(HSVValue)));
        float mask = lerp(1.0, sampleMap(albedo, uv0).a, mat(UseAlphaColorAsHSVMask));

        Surface s;
        s.albedo = lerp(color, hsv, mask);
        s.roughness = sampleMap(roughness, standard ? shifted : i.texcoord10().zw).x;
        s.metal = sampleMap(metal, standard ? shifted : uv01.xy).x;
        s.ao = sampleMap(ao, env::occlusionUv(standard ? shifted : uv23.xy, i.texcoord9().xy, uv23.zw)).x;
        s.normal = unpackNormal(sampleMap(normal, standard ? shifted : i.texcoord9().zw).xy);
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
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float3 tanView = tangentView(-viewPos, i);
        float invLen = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(((tanView.x * 0.0500000007) * bump) * invLen + uv01.x,
                               uv01.y - ((bump * 0.0500000007) * tanView.y) * invLen);
        float3 detailN = unpackNormal(sampleMap(tex49, uvBump).xy), baseN = unpackNormal(sampleMap(normal, uv01.zw).xy);
        float strength = mat(NormalIntensityDetailMap1);
        float3 sum = float3(baseN.x + detailN.x * strength, baseN.y + detailN.y * strength,
                            ((detailN.z - 1.0) * strength + 1.0) + baseN.z);
        float3 facet = floor(sum * mat(QuantizeValue)) / mat(QuantizeValue);
        float3 viewNormal = tangentToView(sum, i);

        float3 viewDir = normalize(-viewPos);
        float nDotV = dot(normalize(viewDir), normalize(tangentToView(facet, i)));
        float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        float facetFresnel =
            saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
        env::GemFresnel fresnel = env::gemFresnel(i);

        // The highlight: where the half vector to the sun meets the normal, wider up close.
        float near = saturate((-20.0 - viewPos.z) * -0.100000001);
        float wider = smoothCurve(near) * (mat(EnvHighlightSizeMultiplierWhenClose) - 1.0) + 1.0;
        float size = saturate(mad(mat(EnvHighlightSize) * wider, 0.100000001, 0.899999976));
        float highlight = abs(dot(normalize(scene::sunDirection() + viewDir), geomNormal)) < size ? 0.0 : 1.0;
        float sun = saturate(scene::sunStrength() * 0.5 - 1.0);
        float sunFade = (smoothCurve(sun) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0;
        float mask = sampleMap(tex45, uv23.xy).x;
        float curve = mask >= 0.5 ? ((mask * 2.0 - 1.0) / (7.00000095 - mask * 6.00000095)) * 0.5 + 0.5
                                  : ((mask * 2.0) / (mask * 1.5 + 0.25)) * 0.5;
        float shine = mat(EnvHighlightMultiplier) * highlight;

        float3 gem = saturate((mat(GemTranslucencyColor).xyz * facetFresnel +
                               (facetFresnel * 0.0200000014) * (1.0 - saturate(0.5 - viewNormal.y * 0.5))) + mat(GemColor).xyz);
        float glow = (lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), mask * mat(EnvEmissiveMaskPower) + fresnel.env) + shine) +
                     mat(EnvBonusFresnelMult) * (fresnel.bonus < mat(EnvBonusFresnelSize) ? 0.0 : 1.0);
        float rough = mat(GemUseRoughnessTexture) > 0.5 ? sampleMap(roughness, uv23.zw).x * mat(GemRoughnessMult)
                                                         : mat(GemRoughnessMult);

        Surface s;
        s.albedo = lerp(gem, scene::sunColor(), ((curve * mat(EnvHighlightAlpha)) * sunFade) * saturate(shine));
        s.roughness = rough * saturate(lerp(mat(EnvRoughnessModifierInner), mat(EnvRoughnessModifierOutter), fresnel.env));
        s.metal = gbuffer::byteLow5(mat(GemSpecularReflectance)) + 0.250980407;
        s.ao = 1.0;
        s.normal = viewNormal;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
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
