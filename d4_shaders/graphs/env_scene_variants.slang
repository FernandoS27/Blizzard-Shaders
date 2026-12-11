// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The scenes' surfaces beyond the standard one: the world-dyed surface on
// other UV sets with light passing through, glass, and the variants that
// differ from `scene_def_gbuff_basic` in a node or two.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The world-dyed colour, brightened, with Helltide's desaturation; the albedo
/// on the third and fourth UVs, the dye's mask on TEXCOORD9.
float3 d4PhysicalTranslucencyColor(D4Interpolants i)
{
    float3 world = mul(d4InverseView(), float4(i.viewPosition(), 1.0)).xyz;
    float3 worldNormal = mul((float3x3)d4InverseView(), i.viewNormal());
    float3 base = d4Sample(albedo, i.texcoord7().zw).rgb;
    float3 dyed = d4WorldDye(base, world, worldNormal, i.texcoord9().xy);
    float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base) * mat(EnvAlbedoBrightness));
    return lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
}

/// `scene_def_gbuff_PhysicalTranslucency`: EnvWorldDyeHsv's surface on other
/// UV sets, its dithered glow optionally divided by the exposure, and light
/// passing through coloured by the map or the colour before its HSV shift.
public struct EnvPhysicalTranslucency : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.zw);
        float3 color = d4PhysicalTranslucencyColor(i);
        float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                               mat(HSVSaturation), mat(HSVValue)));
        color = lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask)));

        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.zw : float2(0.0, 0.0);
        float2 aoUv = uv;
        if (mat(OverrideAOUVSet) == 1.0)
            aoUv = uv23.zw;
        else if (mat(OverrideAOUVSet) == 2.0)
            aoUv = uv23.xy;

        float threshold = d4DitherThreshold(i.position().xy);
        float visible = i.color0().x >= threshold ? 1.0 : 0.0;
        float alpha = saturate(mat(AlphaScalar) * base.a);
        float roughnessLerp = mat(EnvRoughnessLerp) * 2.0;
        float glow = threshold <= 0.0 ? 0.00499999989 : 0.0;

        D4Surface s;
        s.albedo = color;
        s.roughness = lerp(d4Sample(roughness, uv).x * saturate(roughnessLerp), 1.0, saturate(roughnessLerp - 1.0));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, aoUv).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? d4Unexposed(glow) : glow;
        s.coverage = lerp(visible, visible * alpha, mat(EnvAlphaInfluence));
        s.alpha = alpha;
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        D4Surface unshifted = s;
        unshifted.albedo = d4PhysicalTranslucencyColor(i);
        return d4Layered2Translucency(unshifted, i.texcoord7().xy);
    }
};

/// The targets' w for light passing through glass and gems: @p tint (gamma
/// 2.2) in four bits each of RT0.w and RT3.w over fixed low bits, its green in
/// RT2.w; RT1.w 0.
float4 d4ClearLight(float3 tint)
{
    float3 c = pow(tint, 0.454545438);
    return float4(round(c.x * 15.0) * 0.0627451017 + 0.0470588244, 0.0, max(0.00392156886, c.y),
                  round(c.z * 15.0) * 0.0627451017 + 0.0156862754);
}

/// Glass's shares of a texel: the glass map raised to a power the emissive
/// multipliers set, its fresnel, and the albedo it is mixed with. With
/// StandardTextureUVType set, each map takes a UV set of its own.
struct D4Glass
{
    float4 base;     ///< the albedo map
    float3 normal;   ///< tangent space
    float exponent;  ///< (EmissiveMultiplierSun + 2) + EmissiveMultiplier
    float glass;     ///< how much of the texel is glass
    float fresnel;
};

D4Glass d4Glass(D4Interpolants i)
{
    bool standard = mat(StandardTextureUVType) == 0.0;
    float2 uv = i.texcoord8().xy;
    D4Glass g;
    g.base = d4Sample(albedo, uv);
    g.normal = d4UnpackNormal(d4Sample(normal, standard ? uv : i.texcoord9().zw).xy);
    float d = dot(normalize(normalize(-i.viewPosition())), normalize(d4TangentToView(g.normal, i)));
    float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
    g.fresnel = saturate(exp2(log2((1.0 - d) - (abs(d) - d) * doubleSided) * mat(FresnelPower)) * mat(FresnelSlope));
    g.exponent = (mat(EmissiveMultiplierSun) + 2.0) + mat(EmissiveMultiplier);
    g.glass = saturate(exp2(log2(d4Sample(tex108, uv).x) * g.exponent));
    return g;
}

/// `scene_def_gbuff_glass`: the world-dyed albedo where the glass map is clear,
/// the translucency colour where it is glass, both glowing at the rim and in a
/// glint facing away from the sun; glass dithered in passes light through.
public struct EnvGlass : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        bool standard = mat(StandardTextureUVType) == 0.0;
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        D4Glass g = d4Glass(i);
        float a = g.base.a;
        float3 dyed = d4WorldDye(g.base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord10().zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : g.base.rgb;

        float3 tint = mat(TranslucencyColor).xyz;
        float3 lit = saturate(tint * g.exponent * color) * (g.glass * a);
        float3 through = (g.glass * (1.0 - a)) * tint;
        float3 clear = ((1.0 - g.glass) * a) * color;
        color = float3((lit.x + through.x) + clear.x, (clear.y + through.y) + lit.y, (clear.z + through.z) + lit.z);
        color = saturate(mat(EnvAlbedoBrightness) * color);

        float3 n = d4TangentToView(g.normal, i);
        float glint = saturate(saturate(d4SunStrength() * 0.00999999978) * 0.100000001 *
                               exp2(log2(1.0 - dot(d4SunDirection(), n)) * 10.0));
        float rim = (1.0 - g.fresnel) * mat(EmissiveMultiplier);
        float glow = g.glass * mat(EmissiveMultiplier) * (glint * mat(EmissiveMultiplierSun) + rim) *
                     d4Sample(tex86, i.texcoord10().xy).x;
        float threshold = d4DitherThreshold(i.position().xy);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, standard ? uv23.xy : i.texcoord11().xy).x,
                                      mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, standard ? uv23.xy : uv01.xy).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(standard ? uv23.xy : uv01.zw, uv23.zw, i.texcoord9().xy)).x;
        s.normal = g.normal;
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = saturate(saturate(rim - 1.0) + a);
        return s;
    }

    /// Light passes where the glass outshines its rim, dithered; RT1.w stays 0.
    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        D4Glass g = d4Glass(i);
        float4 w = float4(0.0, 0.0, 0.0, 0.0);
        if (saturate(g.glass * (1.0 - g.fresnel) - mat(EmissiveMultiplier)) >= d4DitherNoise(i.position().xy) * 0.25 + 0.375)
            w = d4ClearLight((g.glass * g.base.a) * mat(TranslucencyColor).xyz);
        return w;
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

/// The view-space @p v in tangent space, unnormalised, as the parallax and the
/// gems' bump read it (the bitangent's first term associated as the game's
/// compiler did).
float3 d4TangentView(float3 v, D4Interpolants i)
{
    float4 t = i.viewTangent();
    float3 n = i.viewNormal(), c = cross(n, t.xyz);
    return float3(mad(t.z, v.z, mad(t.y, v.y, t.x * v.x)),
                  mad(c.z * t.w, v.z, mad(c.y * t.w, v.y, (t.w * v.x) * c.x)),
                  mad(n.z, v.z, mad(n.y, v.y, n.x * v.x)));
}

/// The height at @p uv, its gradients those of the unshifted UV.
float d4PomHeight(float2 uv, float2 dx, float2 dy) { return albedo.SampleGrad(pomSampler, uv, dx, dy).a; }

/// The parallax's steps along a tangent-space ray whose cosine with the
/// normal is @p cosine: from EnvPomMaxSamples facing it to EnvPomMinSamples
/// along it, both clamped to [1, 32] (after the game's cap of 10).
int d4PomSteps(float cosine)
{
    float most = clamp(min(mat(EnvPomMaxSamples), 10.0), 1.0, 32.0);
    float least = clamp(min(mat(EnvPomMinSamples), 10.0), 1.0, 32.0);
    return min(max(int(floor(cosine * (least - most) + most)), 1), 32);
}

/// `scene_def_gbuff_parallaxocclusion`: the world-dyed surface on UVs stepped
/// through the albedo's alpha as a height map, shadowed by marching the
/// height from there towards a fixed light; no glow.
public struct EnvParallaxOcclusion : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float2 uv0 = uv01.zw, dx = d4DdxCoarse(uv0), dy = d4DdyCoarse(uv0);
        float height = mat(EnvPomHeight);

        float3 nrm = i.viewNormal(), tv = d4TangentView(-i.viewPosition(), i);
        float3 ray = float3(tv.x, -tv.y, tv.z);
        float r = rsqrt(dot(ray, ray));
        float z = ray.z * r;
        float2 offset = ray.xy * height * r * (sqrt(1.0 - z * z) / z);

        int steps = d4PomSteps(abs(nrm.z));
        float stepHeight = 1.0 / float(steps);
        float2 step = stepHeight * offset;
        float2 uv = uv0;
        float layer = 1.0, previous = 1.0, h = 1.0;
        for (int k = 0; k < steps; k++)
        {
            uv -= step;
            h = d4PomHeight(uv, dx, dy);
            layer -= stepHeight;
            if (h > layer)
                break;
            previous = h;
        }
        float above = layer + stepHeight;
        float after = layer - h, before = above - previous;
        float hit = (before * layer - after * above) / ((before + 0.00100000005) - after);
        float2 shifted = uv0 - (1.0 - hit) * offset;

        // The self-shadow towards a light fixed at (1, 1, 1) in the world.
        float3 light = d4ViewToTangent(mul((float3x3)d4View(), float3(0.5, 0.5, 0.5)), i);
        float shadow;
        if (light.z < 0.0)
            shadow = 0.0;
        else
        {
            float3 l = float3(light.x, -light.y, light.z);
            float lr = rsqrt(dot(l, l));
            float lz = light.z * lr;
            int lightSteps = d4PomSteps(abs(lz));
            float lightStep = 1.0 / float(lightSteps);
            float2 march = l.xy * height * lr * (sqrt(1.0 - lz * lz) / lz) * lightStep;
            float penumbra = mat(EnvPomShadowPenumbra) * 0.00999999978;
            float level = d4PomHeight(shifted, dx, dy) + 0.00100000005;
            float2 at = shifted;
            shadow = 1.0;
            for (int j = 0; j < lightSteps; j++)
            {
                at += march;
                float above2 = d4PomHeight(at, dx, dy);
                level += lightStep;
                if (level < above2)
                {
                    float depth = (1.0 - float(j) / float(lightSteps)) * (above2 - level);
                    shadow = min(shadow, penumbra * ((1.0 - depth) / depth));
                }
            }
        }
        shadow = saturate((1.0 - mat(EnvPomShadowOpacity)) + shadow);

        bool standard = mat(StandardTextureUVType) == 0.0;
        float3 base = d4Sample(albedo, shifted).rgb;
        float3 dyed = d4WorldDye(base, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord10().xy);
        float3 color = (mat(EnvWorldDyeActive) > 0.5 ? dyed : base) * shadow;
        float3 hsv = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                           mat(HSVSaturation), mat(HSVValue)));
        float mask = lerp(1.0, d4Sample(albedo, uv0).a, mat(UseAlphaColorAsHSVMask));

        D4Surface s;
        s.albedo = lerp(color, hsv, mask);
        s.roughness = d4Sample(roughness, standard ? shifted : i.texcoord10().zw).x;
        s.metal = d4Sample(metal, standard ? shifted : uv01.xy).x;
        s.ao = d4Sample(ao, d4AoUv(standard ? shifted : uv23.xy, i.texcoord9().xy, uv23.zw)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, standard ? shifted : i.texcoord9().zw).xy);
        s.emission = 0.0;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};

/// Row 48's z [inferred: the world height the gems' directional glow is
/// measured from; writer not traced].
float d4GemBaseHeight() { return gStatic[48].z; }

/// The gems' fresnels on the vertex normal (both sides where FresnelDoubleSided).
struct D4GemFresnel
{
    float env;    ///< EnvFresnelPower and Slope: the glow's and roughness's blend
    float bonus;  ///< FresnelPower and Slope, inverted where FresnelInverse
};

D4GemFresnel d4GemFresnel(D4Interpolants i)
{
    float d = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
    float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
    float rim = log2((1.0 - d) - (abs(d) - d) * doubleSided);
    D4GemFresnel f;
    f.env = saturate(exp2(rim * mat(EnvFresnelPower)) * mat(EnvFresnelSlope));
    float bonus = saturate(exp2(rim * mat(FresnelPower)) * mat(FresnelSlope));
    f.bonus = saturate(ceil(mat(FresnelInverse))) * (bonus * -2.0 + 1.0) + bonus;
    return f;
}

/// `prop_def_gbuff_gem`, `scene_def_gbuff_gem`: a faceted surface (the detail
/// map, pushed by BumpHeight along the view, over the normal map, quantized)
/// coloured by its facets' fresnel, its glow between inner and outer by the
/// vertex fresnel, a highlight where the half vector to the sun meets the
/// normal, and light passing through in the ice's colours.
public struct EnvGem : ID4ViewTranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float3 p = i.viewPosition(), g = i.viewNormal();
        float3 tv = d4TangentView(-p, i);
        float r = rsqrt(dot(tv, tv));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(((tv.x * 0.0500000007) * bump) * r + uv01.x, uv01.y - ((bump * 0.0500000007) * tv.y) * r);
        float3 nx = d4UnpackNormal(d4Sample(tex49, uvBump).xy), nb = d4UnpackNormal(d4Sample(normal, uv01.zw).xy);
        float k = mat(NormalIntensityDetailMap1);
        float3 sum = float3(nb.x + nx.x * k, nb.y + nx.y * k, ((nx.z - 1.0) * k + 1.0) + nb.z);
        float3 facet = floor(sum * mat(QuantizeValue)) / mat(QuantizeValue);
        float3 n = d4TangentToView(sum, i);

        float3 vd = normalize(-p);
        float d = dot(normalize(vd), normalize(d4TangentToView(facet, i)));
        float doubleSided = mat(FresnelDoubleSided) < 0.5 ? 0.0 : 1.0;
        float facetFresnel =
            saturate(exp2(log2((1.0 - d) - (abs(d) - d) * doubleSided) * mat(FresnelPower)) * mat(FresnelSlope));
        D4GemFresnel f = d4GemFresnel(i);

        // The highlight: where the half vector to the sun meets the normal, wider up close.
        float near = saturate((-20.0 - p.z) * -0.100000001);
        float wider = near * near * (3.0 - near * 2.0) * (mat(EnvHighlightSizeMultiplierWhenClose) - 1.0) + 1.0;
        float size = saturate(mad(mat(EnvHighlightSize) * wider, 0.100000001, 0.899999976));
        float highlight = abs(dot(normalize(d4SunDirection() + vd), g)) < size ? 0.0 : 1.0;
        float sun = saturate(d4SunStrength() * 0.5 - 1.0);
        float sunFade = (sun * sun * (3.0 - sun * 2.0) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0;
        float mask = d4Sample(tex45, uv23.xy).x;
        float curve = mask >= 0.5 ? ((mask * 2.0 - 1.0) / (7.00000095 - mask * 6.00000095)) * 0.5 + 0.5
                                  : ((mask * 2.0) / (mask * 1.5 + 0.25)) * 0.5;
        float shine = mat(EnvHighlightMultiplier) * highlight;

        float3 gem = saturate((mat(GemTranslucencyColor).xyz * facetFresnel +
                               (facetFresnel * 0.0200000014) * (1.0 - saturate(0.5 - n.y * 0.5))) + mat(GemColor).xyz);
        float glow = (lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), mask * mat(EnvEmissiveMaskPower) + f.env) + shine) +
                     mat(EnvBonusFresnelMult) * (f.bonus < mat(EnvBonusFresnelSize) ? 0.0 : 1.0);
        float rough = mat(GemUseRoughnessTexture) > 0.5 ? d4Sample(roughness, uv23.zw).x * mat(GemRoughnessMult)
                                                         : mat(GemRoughnessMult);

        D4Surface s;
        s.albedo = lerp(gem, d4SunColor(), ((curve * mat(EnvHighlightAlpha)) * sunFade) * saturate(shine));
        s.roughness = rough * saturate(lerp(mat(EnvRoughnessModifierInner), mat(EnvRoughnessModifierOutter), f.env));
        s.metal = round(mat(GemSpecularReflectance) * 31.0) * 0.00392156886 + 0.250980407;
        s.ao = 1.0;
        s.normal = n;
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }

    /// The ice's colour, inner to outer by the vertex fresnel and the height
    /// over the base (in the bounds' height), lifted by its base.
    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float4 row = d4InverseView()[2];
        float3 p = i.viewPosition();
        float above = ((row.w - d4GemBaseHeight()) + mad(row.z, p.z, mad(row.y, p.y, row.x * p.x))) / d4BoundsMax().z;
        float t = mat(EnvDirectionalEmissive) * clamp(above + 0.5, 0.0, 1.0) + d4GemFresnel(i).env;
        return d4ClearLight(saturate(lerp(mat(EnvIceTranslucencyColorInner).xyz, mat(EnvIceTranslucencyColorOutter).xyz, t) +
                                     mat(EnvIceTranslucencyBase)));
    }
};
