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
    static void finish(inout D4ActorSurface s, float3 overlaid, HeroFinishIn inputs, D4Interpolants i);
}

/// No finish: the overlaid colour is the albedo.
public struct HeroFinishNone : IHeroFinish
{
    public static void finish(inout D4ActorSurface s, float3 overlaid, HeroFinishIn inputs, D4Interpolants i) { s.albedo = overlaid; }
};

/// How a hero surface weighs its emissive map, colours the emission and sums it.
public interface IHeroEmissive
{
    /// What the inverted fresnel weighs on the emissive map.
    static float inverse();
    /// The emissive colour map's colour, @p uv its UV set's.
    static float3 color(float2 uv, float4 obj, D4Interpolants i);
    /// The emission before exposure, from the emissive term, the rim glow and the hit flash's.
    static float sum(float emissive, float glow, float flash) { return (emissive + glow) + flash; }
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
    public override static float sum(float emissive, float glow, float flash) { return (flash + glow) + emissive; }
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
    public static float inverse() { return d4Switch(mat(FresnelInverseEmissive)); }
    public static float3 color(float2 uv, float4 obj, D4Interpolants i)
    {
        float phase = mat(FlowSpeed) * 3.0 * d4Time();
        float phaseA = frac(phase), phaseB = frac(phase + 0.5);
        float2 flow = (d4Sample(tex88, i.texcoord15().xy).xy * 2.0 - 1.0) * (mat(FlowPower) * -3.0);
        float3 colorA = d4Sample(tex11, float2(phaseA * flow.x + uv.x, phaseA * flow.y + uv.y)).xyz;
        float3 colorB = d4Sample(tex11, float2(phaseB * flow.x + uv.x, phaseB * flow.y + uv.y)).xyz;
        return lerp(colorA, colorB, abs((phaseA - 0.5) * 2.0));
    }
    public static float term(float mask, float emMap, float4 uvE)
    {
        return (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier);
    }
    public static float3 lay(float3 base, float3 emColor, float emLerp) { return lerp(base, emColor, emLerp); }
};

/// `_iridescent`: a band of a fresnel (on the normal leant toward the vertex normal)
/// turns the albedo's hue and caps its saturation, where its mask (TEXCOORD17) and the
/// metal allow; a grey dyed pixel takes the grey dye's saturation first.
public struct HeroIridescence : IHeroFinish
{
    public static void finish(inout D4ActorSurface s, float3 overlaid, HeroFinishIn inputs, D4Interpolants i)
    {
        float power = mat(IridescentFresnelPower);
        float inverse = d4Switch(mat(IridescentFresnelInverse));
        power = d4IridescentPower(power, inverse);
        float3 leant = (inputs.g - inputs.nvf) * mat(FresnelVertexNormalInfluence) + inputs.nvf;
        float fresnel = saturate(d4Pow(1.0 - dot(inputs.v, normalize(leant)), power));
        fresnel = d4InvertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = d4SmoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = d4SmoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float band = (hi - lo) * mat(IridescentFresnelSlope);

        float3 hsv = d4RgbToHsv(overlaid);
        float grey = ceil(d4Sample(tex54, inputs.dyeMaskUv).x) * (1.0 - ceil(hsv.y));
        float greySat =
            (grey * band) * (mat(GrayscaleDyeSaturationMultiplier) * mat(IridescentMaximumSaturation) - hsv.y) + hsv.y;
        float3 hsvGreyed = d4RgbToHsv(d4HsvToRgb(float3(hsv.x, greySat, hsv.z)));
        float shift = mat(IridescenceIntensity) * band;
        float cappedSat = (min(max(hsvGreyed.y, 0.0), mat(IridescentMaximumSaturation)) - hsvGreyed.y) * shift + hsvGreyed.y;
        float3 irid = d4HsvToRgb(float3(frac(hsvGreyed.x + shift), cappedSat, hsvGreyed.z));
        float iridAmount = d4Sample(tex108, i.texcoord17().xy).x * ((s.metal - 1.0) * mat(IridescentMetalFactor) + 1.0);
        s.albedo = lerp(overlaid, irid, iridAmount);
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
    public override static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord12().xy, i.texcoord13().xy); }
    public override static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord17().zw, i.texcoord14().xy); }
    public override static float4 detailUvs(D4Interpolants i) { return i.texcoord18(); }
    public override static float4 detailUvs2(D4Interpolants i) { return float4(i.texcoord19().zw, i.texcoord19().xy); }
    public override static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord15().xy, i.texcoord16().xy); }
};

/// `hero_opaque_emissiveFlow`: metal and AO on 11, albedo and the normal on 12, the
/// detail sets on 13 and 14 (the dye mask on 14's zw), the emissive map on 15's zw and its
/// colour on 16's zw; the mask distorted by 16's xy; frost on 10's z.
public struct HeroFlowOpaque : IHeroVariant
{
    public override static float4 baseUvs(D4Interpolants i) { return float4(i.texcoord11().xy, i.texcoord12().xy); }
    public override static float4 aoNormalUvs(D4Interpolants i) { return float4(i.texcoord11().zw, i.texcoord12().zw); }
    public override static float2 emissiveMaskUv(float4 uv0, D4Interpolants i)
    {
        return mat(EmissiveDistortion) * (d4Sample(tex106, i.texcoord16().xy).xy * 2.0 - 1.0) + uv0.xy;
    }
    public override static float frostMask(D4Interpolants i) { return i.texcoord10().z; }
    public override static float4 detailUvs(D4Interpolants i) { return i.texcoord13(); }
    public override static float4 detailUvs2(D4Interpolants i) { return i.texcoord14(); }
    public override static float4 emissiveUvs(D4Interpolants i) { return float4(i.texcoord15().zw, i.texcoord16().zw); }
};

/// The position's angle around one of the bounds' axes and its height along it, the
/// position mirrored through the origin when asked (the bounds are not).
float2 heroCylinderUv(float3 obj)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 lo = d4BoundsMin().xyz, hi = d4BoundsMax().xyz, objTurned = obj;
    if (dir == 1.0)
    {
        objTurned = obj.zxy;
        lo = lo.zxy;
        hi = hi.zxy;
    }
    else if (dir == 2.0)
    {
        objTurned = obj.yzx;
        lo = lo.yzx;
        hi = hi.yzx;
    }
    objTurned = mat(InvertCylindricalUVs) > 0.5 ? -objTurned : objTurned;
    float x = (objTurned.x - lo.x) / (hi.x - lo.x) * 2.0 - 1.0;
    float y = (objTurned.y - lo.y) / (hi.y - lo.y) * 2.0 - 1.0;
    return float2(d4AngleTurns(y, x), 1.0 - (objTurned.z - lo.z) / (hi.z - lo.z));
}

/// `_parallax_iridescent`: a second, emissive layer where the mask (TEXCOORD17) passes a
/// half: two bump-offset reads of a pattern and the albedo's peak, or a distorted
/// alpha noise; and, past a quarter, a gradient ramp read by a noisy fresnel that tints
/// the albedo by the layer's colour.
public struct HeroParallaxIridescence : IHeroFinish
{
    public static void finish(inout D4ActorSurface s, float3 overlaid, HeroFinishIn inputs, D4Interpolants i)
    {
        d4ParallaxIridescence(s, overlaid, inputs.v, inputs.nvf, inputs.nfin, i.texcoord14().zw, i.texcoord12().zw, i.texcoord13().zw,
                              i.texcoord17().xy, i);
    }
};

/// The parallax iridescence over @p overlaid, given the view, the final normal
/// (unnormalised and normalised) and the UVs of the distortion, the two alpha noises
/// and the mask.
public void d4ParallaxIridescence(inout D4ActorSurface s, float3 overlaid, float3 viewDir, float3 nvf, float3 nfin,
                                  float2 distortionUv, float2 noise1Uv, float2 noise2Uv, float2 maskUv, D4Interpolants i)
{
    float3 p = i.viewPosition(), g = i.viewNormal(), vd = -p;
    float4 t = i.viewTangent(), obj = i.texcoord7();
    float2 uv0 = i.texcoord8().xy;
    float gDotV = dot(viewDir, normalize(g));

    // The UV distortion: a map scrolled by the actor's clock, plus the normal's lean.
    float2 distortXy = d4SampleWith(tex105, uvNoiseSampler, distortionUv).xy * 2.0 - 1.0;
    float2 lean = float2(((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength)) * d4ActorUvClock() +
                             nvf.x * 3.0,
                         ((mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength)) * d4ActorUvClock() +
                             nvf.y * 3.0);
    // The view in tangent space, for the bump offsets.
    float3 tanView = d4TangentView(vd, g, t);
    float invViewLen = rsqrt(dot(tanView, tanView));
    float facing = (exp2(log2(1.0 - gDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
    float bump = mat(BumpHeight) - 0.5;
    float offset2 = bump * (mat(Noise2BumpOffset) * facing), offset1 = bump * (mat(Noise1BumpOffset) * facing);
    float2 uvNoise2 = float2((mat(UVDistortionNoise2Strength) * lean.x + noise2Uv.x) + (offset2 * tanView.x) * invViewLen,
                             (mat(UVDistortionNoise2Strength) * lean.y + noise2Uv.y) - (offset2 * tanView.y) * invViewLen);
    float2 uvNoise1 = float2((mat(UVDistortionNoise1Strength) * lean.x + noise1Uv.x) + (offset1 * tanView.x) * invViewLen,
                             (mat(UVDistortionNoise1Strength) * lean.y + noise1Uv.y) - (offset1 * tanView.y) * invViewLen);
    float alphaNoise = saturate((d4SampleWith(tex98, uvNoiseSampler, uvNoise2).x * mat(AlphaNoiseMultiplier)) *
                                d4SampleWith(tex97, uvNoiseSampler, uvNoise1).x);

    // The pattern, read twice along the view by the leant normal's fresnel.
    bool cylinder = mat(CustomGradientIridescentUVType) == 1.0;
    float2 uvPattern = cylinder ? heroCylinderUv(obj.xyz) : uv0;
    float2 uvBump = d4MatTexTransform(D4_MATTEX_BUMP, uvPattern);
    float3 leant = (g - nvf) * mat(FresnelVertexNormalInfluence) + nvf;
    float leanFresnel = d4Pow(1.0 - dot(viewDir, normalize(leant)), mat(IridescentFresnelPower));
    float offsetA = leanFresnel * (mat(BumpHeight) - 0.25), offsetB = leanFresnel * bump;
    float bumpA = d4Sample(tex202, float2((uvBump.x + 0.25) + (offsetA * tanView.x) * invViewLen,
                                          (uvBump.y + 0.25) - (offsetA * tanView.y) * invViewLen)).x;
    float bumpB = d4Sample(tex202, float2((offsetB * tanView.x) * invViewLen + uvBump.x,
                                          uvBump.y - (offsetB * tanView.y) * invViewLen)).x;

    float mask = d4Sample(tex108, maskUv).x;
    float pastQuarter = mask < 0.25 ? 0.0 : 1.0, pastHalf = mask < 0.5 ? 0.0 : 1.0;
    float peakYz = overlaid.y < overlaid.z ? overlaid.z : overlaid.y;
    float peak = exp2(log2(overlaid.x < peakYz ? peakYz : overlaid.x));
    float layer = max((mask < 0.5 ? 0.0 : 0.5) * alphaNoise, peak * pastQuarter + (bumpB + bumpA) * 2.0) * pastHalf;

    // The gradient: a ramp read by the final normal's fresnel and a noise.
    float noise = d4Sample(tex98, d4MatTexTransform(D4_MATTEX_GRADIENT_NOISE, uvPattern)).x * mat(GradientNoiseStrength);
    float shift = mat(GradientShiftStrength) * (d4Pow(1.0 - dot(viewDir, nfin), mat(IridescentFresnelPower)) + noise);
    float2 uvGradient = cylinder ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uv0;
    float grad = d4Sample(tex107, d4MatTexTransform(D4_MATTEX_GRADIENT, uvGradient)).x * pastQuarter;
    float3 ramp = d4Sample(tex89, float2(shift, shift)).xyz * pastQuarter;
    float rampYz = ramp.y < ramp.z ? ramp.z : ramp.y;
    float weight = d4Pow(grad, 0.25) * (ramp.x < rampYz ? rampYz : ramp.x);
    float tint = mat(Emissive2ColorMultiplier) * layer;
    s.albedo = overlaid * (tint + (1.0 - mask)) + weight * (ramp - tint * overlaid);
    s.emission = s.emission + d4Pow(mat(Emissive2Multiplier) * layer, min(mat(Emissive2Power), 0.0199999996));
}

/// The hero surface laid out as the cloth's, its emission by @p E, then finished by @p X.
public struct HeroSurface<D : IHeroDissolve, L : IHeroVariant, E : IHeroEmissive, X : IHeroFinish> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidLastStepwise(d4UnpackNormal(d4Sample(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = L.emissiveMaskUv(uv0, i);
        float emMask = d4Sample(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float mask = d4EmissiveSharpen(emMask);
        float emMap = d4Sample(tex201, uvE.xy).x * d4InvertBy(emFresnel, E.inverse());

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? E.color(uvE.zw, obj, i) : mat(EmissiveColor).xyz;
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = E.lay(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        // The override colour on the rim before the hit flash too, by the mapped normal's glow.
        float glowBefore = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        float wet = d4ActorWetness();
        float highlightFresnel = d4ActorHighlightFresnel(gDotV);
        float3 highlight = d4HighlightColor() * highlightFresnel;
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float glow = d4ActorRimGlow(nvFrostedUnit, height);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);

        D4ActorSurface s;
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         E.sum(E.term(mask, emMap, uvE) * d4BloodEmissionScale(blood),
                               glowBefore, hit.emission())) /
                             d4Exposure(tex151, exposureSampler) +
                         glow;
        s.visible = d4FadeKept(i);
        s.alpha = D.alpha(d4Sample(albedo, uvA.zw).w, d4BoundsAngle(obj), i);
        HeroFinishIn finishIn;
        finishIn.v = v;
        finishIn.nvf = nvFrosted;
        finishIn.nfin = nvFrostedUnit;
        finishIn.g = g;
        finishIn.dyeMaskUv = uvD.zw;
        X.finish(s, lerp(lit, over.xyz, over.w * glow), finishIn, i);
        return s;
    }
};
