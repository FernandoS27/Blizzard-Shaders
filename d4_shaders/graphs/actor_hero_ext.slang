// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' surface variants past the top 30 (`hero_opaque_iridescent` and the
// others): the hero surface as the cloth lays it out, the override colour also on
// the rim before the hit flash, then a finish on the albedo.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// What a finish reads besides the surface it changes.
public struct HeroFinishIn
{
    /// The view direction, normalised twice as the graph does.
    public float3 v;
    /// The final normal in view space, unnormalised and normalised, and the vertex normal.
    public float3 nvf;
    public float3 nfin;
    public float3 g;
    /// The dye mask's UV.
    public float2 dyeMaskUv;
};

/// Sets the albedo from the overlaid colour; may add to the emission.
public interface IHeroFinish
{
    static void finish(inout D4ActorSurface s, float3 overlaid, HeroFinishIn f, D4Interpolants i);
}

/// No finish: the overlaid colour is the albedo.
public struct HeroFinishNone : IHeroFinish
{
    public static void finish(inout D4ActorSurface s, float3 overlaid, HeroFinishIn f, D4Interpolants i) { s.albedo = overlaid; }
};

/// How a hero surface weighs its emissive map, colours the emission and sums it.
public interface IHeroEmissive
{
    /// What the inverted fresnel weighs on the emissive map.
    static float inverse();
    /// The emissive colour map's colour, @p uv its UV set's.
    static float3 color(float2 uv, float4 obj, D4Interpolants i);
    /// The emission before exposure, from the emissive term, the rim glow and the hit flash's.
    static float sum(float emissive, float glow, float flash);
    /// The emissive term before the blood dims it, from the mask, the map and their UVs.
    static float term(float mask, float emMap, float4 uvE);
    /// The albedo with the emissive colour laid over it.
    static float3 lay(float3 base, float3 emColor, float emLerp);
}

/// The colour map by its CBMatTex transform, on its UV set or around the bounds.
public struct HeroEmissiveMapped : IHeroEmissive
{
    public static float inverse() { return mat(FresnelInverseEmissive); }
    public static float3 color(float2 uv, float4 obj, D4Interpolants i)
    {
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uv;
        return d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz;
    }
    public static float sum(float emissive, float glow, float flash) { return (flash + glow) + emissive; }
    public static float term(float mask, float emMap, float4 uvE)
    {
        return (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);
    }
    public static float3 lay(float3 base, float3 emColor, float emLerp) { return lerp(base, emColor, emLerp); }
};

/// `_emissiveFlow`: the colour map dragged along the flow map (TEXCOORD15's xy) in two
/// phases half a period apart, crossfaded; the inverse a switch.
public struct HeroEmissiveFlowing : IHeroEmissive
{
    public static float inverse() { return saturate(ceil(mat(FresnelInverseEmissive))); }
    public static float3 color(float2 uv, float4 obj, D4Interpolants i)
    {
        float phase = mat(FlowSpeed) * 3.0 * d4Time();
        float a = frac(phase), b = frac(phase + 0.5);
        float2 flow = (d4Sample(tex88, i.texcoord15().xy).xy * 2.0 - 1.0) * (mat(FlowPower) * -3.0);
        float3 ca = d4Sample(tex11, float2(a * flow.x + uv.x, a * flow.y + uv.y)).xyz;
        float3 cb = d4Sample(tex11, float2(b * flow.x + uv.x, b * flow.y + uv.y)).xyz;
        return lerp(ca, cb, abs((a - 0.5) * 2.0));
    }
    public static float sum(float emissive, float glow, float flash) { return (emissive + glow) + flash; }
    public static float term(float mask, float emMap, float4 uvE)
    {
        return (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);
    }
    public static float3 lay(float3 base, float3 emColor, float emLerp) { return lerp(base, emColor, emLerp); }
};

/// The base layer's smoothstep, x * x * (3 - 2x), spelled as the graphs compile it.
float heroSmooth01(float x) { return (x * x) * (3.0 - x * 2.0); }

/// `_iridescent`: a band of a fresnel (on the normal leant toward the vertex normal)
/// turns the albedo's hue and caps its saturation, where its mask (TEXCOORD17) and the
/// metal allow; a grey dyed pixel takes the grey dye's saturation first.
public struct HeroIridescence : IHeroFinish
{
    public static void finish(inout D4ActorSurface s, float3 overlaid, HeroFinishIn f, D4Interpolants i)
    {
        float power = mat(IridescentFresnelPower);
        float inverse = saturate(ceil(mat(IridescentFresnelInverse)));
        power = (0.330000013 / power - power) * inverse + power;
        float3 n = (f.g - f.nvf) * mat(FresnelVertexNormalInfluence) + f.nvf;
        float fresnel = saturate(exp2(log2(1.0 - dot(f.v, normalize(n))) * power));
        fresnel = (fresnel * -2.0 + 1.0) * inverse + fresnel;
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = heroSmooth01(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = heroSmooth01(saturate((((edge - 1.0) + width) + fresnel) / width));
        float band = (hi - lo) * mat(IridescentFresnelSlope);

        float3 hsv = d4RgbToHsv(overlaid);
        float grey = ceil(d4Sample(tex54, f.dyeMaskUv).x) * (1.0 - ceil(hsv.y));
        float sat = (grey * band) * (mat(GrayscaleDyeSaturationMultiplier) * mat(IridescentMaximumSaturation) - hsv.y) + hsv.y;
        float3 hsv2 = d4RgbToHsv(d4HsvToRgb(float3(hsv.x, sat, hsv.z)));
        float shift = mat(IridescenceIntensity) * band;
        float sat2 = (min(max(hsv2.y, 0.0), mat(IridescentMaximumSaturation)) - hsv2.y) * shift + hsv2.y;
        float3 irid = d4HsvToRgb(float3(frac(hsv2.x + shift), sat2, hsv2.z));
        float k = d4Sample(tex108, i.texcoord17().xy).x * ((s.metal - 1.0) * mat(IridescentMetalFactor) + 1.0);
        s.albedo = lerp(overlaid, irid, k);
    }
};

// The parallax layer's maps: its distortion (105), its gradient (107) and its bump (202).
#ifdef D4_VK_BINDINGS
#define D4_HERO_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_HERO_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex105
#define D4_T_tex105 t0
#endif
#ifndef D4_T_tex107
#define D4_T_tex107 t0
#endif
#ifndef D4_T_tex202
#define D4_T_tex202 t0
#endif
D4_HERO_ROLE(105)
D4_HERO_ROLE(107)
D4_HERO_ROLE(202)
// The parallax layer's noise sampler (its register per slot, from the translator).
#ifndef D4_S_uvNoiseSampler
#define D4_S_uvNoiseSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_uvNoiseSampler, 2)]]
#endif
SamplerState uvNoiseSampler : register(D4_S_uvNoiseSampler);
// The CBMatTex rows of the parallax layer's transforms: its bump (202), its gradient
// noise (98) and its gradient (107).
#ifndef D4_MATTEX_BUMP
#define D4_MATTEX_BUMP 0
#endif
#ifndef D4_MATTEX_GRADIENT_NOISE
#define D4_MATTEX_GRADIENT_NOISE 0
#endif
#ifndef D4_MATTEX_GRADIENT
#define D4_MATTEX_GRADIENT 0
#endif

/// CBActor 58's y: the UV distortion's clock [inferred: time; row 58 is material parameter 104].
float d4ActorUvClock() { return gActor[58].y; }

/// `_parallax_iridescent`: metal and albedo on 12 and 13, AO on 17's zw and the normal on
/// 14; the detail sets on 18 and 19 (the dye mask on 19's xy); the emissive maps on 15 and 16.
public struct HeroParallax : IHeroVariant
{
    public static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord12().xy, i.texcoord13().xy); }
    public static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord17().zw, i.texcoord14().xy); }
    public static float2 emissiveMaskUv(float4 uv0, D4Interpolants i) { return mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy; }
    public static float frostMask(D4Interpolants i) { return i.texcoord11().z; }
    public static float4 detailUvs(D4Interpolants i) { return i.texcoord18(); }
    public static float4 detailUvs2(D4Interpolants i) { return float4(i.texcoord19().zw, i.texcoord19().xy); }
    public static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord15().xy, i.texcoord16().xy); }
    public static float packedMetal(float4 dyeTex) { return dyeTex.z; }
    public static float3 dye(float3 albedo, float3 dyed, float4 dyeTex)
    {
        return lerp(albedo, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
    }
};

/// `hero_opaque_emissiveFlow`: metal and AO on 11, albedo and the normal on 12, the
/// detail sets on 13 and 14 (the dye mask on 14's zw), the emissive map on 15's zw and its
/// colour on 16's zw; the mask distorted by 16's xy; frost on 10's z.
public struct HeroFlowOpaque : IHeroVariant
{
    public static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord11().xy, i.texcoord12().xy); }
    public static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord11().zw, i.texcoord12().zw); }
    public static float2 emissiveMaskUv(float4 uv0, D4Interpolants i)
    {
        return mat(EmissiveDistortion) * (d4Sample(tex106, i.texcoord16().xy).xy * 2.0 - 1.0) + uv0.xy;
    }
    public static float frostMask(D4Interpolants i) { return i.texcoord10().z; }
    public static float4 detailUvs(D4Interpolants i) { return i.texcoord13(); }
    public static float4 detailUvs2(D4Interpolants i) { return i.texcoord14(); }
    public static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord15().zw, i.texcoord16().zw); }
    public static float packedMetal(float4 dyeTex) { return dyeTex.z; }
    public static float3 dye(float3 albedo, float3 dyed, float4 dyeTex)
    {
        return lerp(albedo, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
    }
};

/// The position's angle around one of the bounds' axes and its height along it, the
/// position mirrored through the origin when asked (the bounds are not).
float2 heroCylinderUv(float3 obj)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 lo = d4BoundsMin().xyz, hi = d4BoundsMax().xyz, q = obj;
    if (dir == 1.0)
    {
        q = obj.zxy;
        lo = lo.zxy;
        hi = hi.zxy;
    }
    else if (dir == 2.0)
    {
        q = obj.yzx;
        lo = lo.yzx;
        hi = hi.yzx;
    }
    q = mat(InvertCylindricalUVs) > 0.5 ? -q : q;
    float x = (q.x - lo.x) / (hi.x - lo.x) * 2.0 - 1.0;
    float y = (q.y - lo.y) / (hi.y - lo.y) * 2.0 - 1.0;
    return float2(atan2(y, x) * 0.159154937 + 0.5, 1.0 - (q.z - lo.z) / (hi.z - lo.z));
}

/// `_parallax_iridescent`: a second, emissive layer where the mask (TEXCOORD17) passes a
/// half: two bump-offset reads of a pattern and the albedo's peak, or a distorted
/// alpha noise; and, past a quarter, a gradient ramp read by a noisy fresnel that tints
/// the albedo by the layer's colour.
public struct HeroParallaxIridescence : IHeroFinish
{
    public static void finish(inout D4ActorSurface s, float3 overlaid, HeroFinishIn f, D4Interpolants i)
    {
        d4ParallaxIridescence(s, overlaid, f.v, f.nvf, f.nfin, i.texcoord14().zw, i.texcoord12().zw, i.texcoord13().zw,
                              i.texcoord17().xy, i);
    }
};

/// The parallax iridescence over @p overlaid, given the view, the final normal
/// (unnormalised and normalised) and the UVs of the distortion, the two alpha noises
/// and the mask.
public void d4ParallaxIridescence(inout D4ActorSurface s, float3 overlaid, float3 v, float3 nvf, float3 nfin,
                                  float2 distortionUv, float2 noise1Uv, float2 noise2Uv, float2 maskUv, D4Interpolants i)
{
    float3 p = i.viewPosition(), g = i.viewNormal(), vd = -p;
    float4 t = i.viewTangent(), obj = i.texcoord7();
    float2 uv0 = i.texcoord8().xy;
    float gDotV = dot(v, normalize(g));

    // The UV distortion: a map scrolled by the actor's clock, plus the normal's lean.
    float2 d = d4SampleWith(tex105, uvNoiseSampler, distortionUv).xy * 2.0 - 1.0;
    float2 lean = float2(((mat(UVDistortion1UStrength) * d.x) * mat(UVDistortionGlobalStrength)) * d4ActorUvClock() + nvf.x * 3.0,
                         ((mat(UVDistortion1VStrength) * d.y) * mat(UVDistortionGlobalStrength)) * d4ActorUvClock() + nvf.y * 3.0);
    // The view in tangent space, for the bump offsets.
    float3 cr = float3(g.y * t.z - g.z * t.y, g.z * t.x - g.x * t.z, g.x * t.y - g.y * t.x);
    float tx = mad(t.z, vd.z, mad(t.y, vd.y, t.x * vd.x));
    float ty = mad(cr.z * t.w, vd.z, mad(cr.y * t.w, vd.y, (t.w * vd.x) * cr.x));
    float tz = mad(g.z, vd.z, mad(g.y, vd.y, g.x * vd.x));
    float rs = rsqrt(dot(float3(tx, ty, tz), float3(tx, ty, tz)));
    float facing = (exp2(log2(1.0 - gDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
    float h5 = mat(BumpHeight) - 0.5;
    float o2 = h5 * (mat(Noise2BumpOffset) * facing), o1 = h5 * (mat(Noise1BumpOffset) * facing);
    float2 uvN2 = float2((mat(UVDistortionNoise2Strength) * lean.x + noise2Uv.x) + (o2 * tx) * rs,
                         (mat(UVDistortionNoise2Strength) * lean.y + noise2Uv.y) - (o2 * ty) * rs);
    float2 uvN1 = float2((mat(UVDistortionNoise1Strength) * lean.x + noise1Uv.x) + (o1 * tx) * rs,
                         (mat(UVDistortionNoise1Strength) * lean.y + noise1Uv.y) - (o1 * ty) * rs);
    float alphaNoise = saturate((d4SampleWith(tex98, uvNoiseSampler, uvN2).x * mat(AlphaNoiseMultiplier)) *
                                d4SampleWith(tex97, uvNoiseSampler, uvN1).x);

    // The pattern, read twice along the view by the leant normal's fresnel.
    bool cylinder = mat(CustomGradientIridescentUVType) == 1.0;
    float2 uvA = cylinder ? heroCylinderUv(obj.xyz) : uv0;
    float2 uvT = d4MatTexTransform(D4_MATTEX_BUMP, uvA);
    float3 n = (g - nvf) * mat(FresnelVertexNormalInfluence) + nvf;
    float lean2 = exp2(log2(1.0 - dot(v, normalize(n))) * mat(IridescentFresnelPower));
    float hq = lean2 * (mat(BumpHeight) - 0.25), hh = lean2 * h5;
    float bumpA = d4Sample(tex202, float2((uvT.x + 0.25) + (hq * tx) * rs, (uvT.y + 0.25) - (hq * ty) * rs)).x;
    float bumpB = d4Sample(tex202, float2((hh * tx) * rs + uvT.x, uvT.y - (hh * ty) * rs)).x;

    float m = d4Sample(tex108, maskUv).x;
    float k1 = m < 0.25 ? 0.0 : 1.0, k2 = m < 0.5 ? 0.0 : 1.0;
    float peakYz = overlaid.y < overlaid.z ? overlaid.z : overlaid.y;
    float peak = exp2(log2(overlaid.x < peakYz ? peakYz : overlaid.x));
    float layer = max((m < 0.5 ? 0.0 : 0.5) * alphaNoise, peak * k1 + (bumpB + bumpA) * 2.0) * k2;

    // The gradient: a ramp read by the final normal's fresnel and a noise.
    float noise = d4Sample(tex98, d4MatTexTransform(D4_MATTEX_GRADIENT_NOISE, uvA)).x * mat(GradientNoiseStrength);
    float shift = mat(GradientShiftStrength) * (exp2(log2(1.0 - dot(v, nfin)) * mat(IridescentFresnelPower)) + noise);
    float2 uvC = cylinder ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uv0;
    float grad = d4Sample(tex107, d4MatTexTransform(D4_MATTEX_GRADIENT, uvC)).x * k1;
    float3 ramp = d4Sample(tex89, float2(shift, shift)).xyz * k1;
    float rampYz = ramp.y < ramp.z ? ramp.z : ramp.y;
    float weight = exp2(log2(grad) * 0.25) * (ramp.x < rampYz ? rampYz : ramp.x);
    float tint = mat(Emissive2ColorMultiplier) * layer;
    s.albedo = overlaid * (tint + (1.0 - m)) + weight * (ramp - tint * overlaid);
    s.emission = s.emission + exp2(log2(mat(Emissive2Multiplier) * layer) * min(mat(Emissive2Power), 0.0199999996));
}

/// The hero surface laid out as the cloth's, its emission by @p E, then finished by @p X.
public struct HeroSurface<D : IHeroDissolve, L : IHeroVariant, E : IHeroEmissive, X : IHeroFinish> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it.
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((ra * z2) * a.x + k2 * n2.x * za, (ra * z2) * a.y + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3(b.x * z3 * rb + k3 * n3.x * zb2, b.y * z3 * rb + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvD.zw).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                           : (uint(d4Sample(tex54, uvD.zw).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = L.emissiveMaskUv(uv0, i);
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = d4Sample(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float mask = mat(UseSharpen) > 0.5 ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + emMask) / (sharpen * 2.0))
                                           : emMask;
        float emMap = d4Sample(tex201, uvE.xy).x * (E.inverse() * (emFresnel * -2.0 + 1.0) + emFresnel);

        float roughDetail = saturate((((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     dyedRough);
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? E.color(uvE.zw, obj, i) : mat(EmissiveColor).xyz;
        float3 base = L.dye(albedoMap, dyed, dyeTex);
        float3 nvf = mul(nf, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = E.lay(base, emColor, emLerp);
        float3 nfin = normalize(nvf);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float tintFresnel = d4HitFlashByMode(d4HitFlashTintShape().y, flash);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dyeTex) : d4Sample(metal, uvA.xy).x;
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float metalness = metalMap - metalMap * blood;
        float tintWeight = exp2(log2(saturate(tintFresnel)) * hf.y);
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        // The override colour on the rim before the hit flash too, by the mapped normal's glow.
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float highlightFresnel = exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
        float glow = d4ActorRimGlow(nfin, height);
        float3 lit = mad(0.25, highlight, lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost));
        float roughWet = (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0) * lerp(roughDetail, 0.100000001, blood);
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         E.sum(E.term(mask, emMap, uvE) * (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017),
                               glowBefore, proximity * flashBoosted)) /
                             d4Exposure(tex151, exposureSampler) +
                         glow;
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = D.alpha(d4Sample(albedo, uvA.zw).w, d4BoundsAngle(obj), i);
        HeroFinishIn f;
        f.v = v;
        f.nvf = nvf;
        f.nfin = nfin;
        f.g = g;
        f.dyeMaskUv = uvD.zw;
        X.finish(s, lerp(lit, over.xyz, over.w * glow), f, i);
        return s;
    }
};
