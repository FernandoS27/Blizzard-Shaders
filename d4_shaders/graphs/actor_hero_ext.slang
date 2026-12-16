// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' surface variants past the top 30 (`hero_opaque_iridescent` and the
// others): the hero surface as the cloth lays it out, the override colour also on
// the rim before the hit flash, then a finish on the albedo.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// What a finish reads besides the surface it changes.
public struct HeroFinishIn
{
    /// The view direction, normalised twice as the graph does.
    public float3 viewVec;
    /// The final normal in view space, unnormalised and normalised, and the vertex normal.
    public float3 viewNormal;
    public float3 unitViewNormal;
    public float3 geomNormal;
    /// The dye mask's UV.
    public float2 dyeMaskUv;
};

/// Sets the albedo from the overlaid colour; may add to the emission.
public interface IHeroFinish
{
    static void finish(inout actor::Surface s, float3 overlaid, HeroFinishIn inputs, Interpolants i);
}

/// No finish: the overlaid colour is the albedo.
public struct HeroFinishNone : IHeroFinish
{
    public static void finish(inout actor::Surface s, float3 overlaid, HeroFinishIn inputs, Interpolants i) { s.albedo = overlaid; }
};

/// How a hero surface weighs its emissive map, colours the emission and sums it.
public interface IHeroEmissive
{
    /// What the inverted fresnel weighs on the emissive map.
    static float inverse();
    /// The emissive colour map's colour, @p uv its UV set's.
    static float3 color(float2 uv, float4 obj, Interpolants i);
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
    public static float3 color(float2 uv, float4 obj, Interpolants i)
    {
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(obj) : uv;
        return sampleMap(tex11, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz;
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
    public static float inverse() { return asSwitch(mat(FresnelInverseEmissive)); }
    public static float3 color(float2 uv, float4 obj, Interpolants i)
    {
        float phase = mat(FlowSpeed) * 3.0 * scene::time();
        float phaseA = frac(phase), phaseB = frac(phase + 0.5);
        float2 flow = (sampleMap(tex88, i.texcoord15().xy).xy * 2.0 - 1.0) * (mat(FlowPower) * -3.0);
        float3 colorA = sampleMap(tex11, float2(phaseA * flow.x + uv.x, phaseA * flow.y + uv.y)).xyz;
        float3 colorB = sampleMap(tex11, float2(phaseB * flow.x + uv.x, phaseB * flow.y + uv.y)).xyz;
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
    public static void finish(inout actor::Surface s, float3 overlaid, HeroFinishIn inputs, Interpolants i)
    {
        float power = mat(IridescentFresnelPower);
        float inverse = asSwitch(mat(IridescentFresnelInverse));
        power = actor::iridescentPower(power, inverse);
        float3 leant = (inputs.geomNormal - inputs.viewNormal) * mat(FresnelVertexNormalInfluence) + inputs.viewNormal;
        float fresnel = saturate(powExp2(1.0 - dot(inputs.viewVec, normalize(leant)), power));
        fresnel = invertBy(fresnel, inverse);
        float cut = 1.0 - mat(IridescenceCutoff);
        float edge = cut * 0.5 * mat(IridescenceCutoffContrast);
        float width = (1.0 - mat(IridescenceCutoffContrast)) * cut;
        float lo = smoothCurve(saturate(((-1.0 - edge) + fresnel) / width));
        float hi = smoothCurve(saturate((((edge - 1.0) + width) + fresnel) / width));
        float band = (hi - lo) * mat(IridescentFresnelSlope);

        float3 hsv = rgbToHsv(overlaid);
        float grey = ceil(sampleMap(tex54, inputs.dyeMaskUv).x) * (1.0 - ceil(hsv.y));
        float greySat =
            (grey * band) * (mat(GrayscaleDyeSaturationMultiplier) * mat(IridescentMaximumSaturation) - hsv.y) + hsv.y;
        float3 hsvGreyed = rgbToHsv(hsvToRgb(float3(hsv.x, greySat, hsv.z)));
        float shift = mat(IridescenceIntensity) * band;
        float cappedSat = (min(max(hsvGreyed.y, 0.0), mat(IridescentMaximumSaturation)) - hsvGreyed.y) * shift + hsvGreyed.y;
        float3 irid = hsvToRgb(float3(frac(hsvGreyed.x + shift), cappedSat, hsvGreyed.z));
        float iridAmount = sampleMap(tex108, i.texcoord17().xy).x * ((s.metal - 1.0) * mat(IridescentMetalFactor) + 1.0);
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

namespace diablo4::actor
{
/// CBActor 58's y: the UV distortion's clock [inferred: time; row 58 is material parameter 104].
float uvClock() { return gActor[58].y; }

/// The parallax iridescence over @p overlaid, given the view, the final normal
/// (unnormalised and normalised) and the UVs of the distortion, the two alpha noises
/// and the mask.
public void parallaxIridescence(inout Surface s, float3 overlaid, float3 viewDir, float3 nvf, float3 nfin,
                                  float2 distortionUv, float2 noise1Uv, float2 noise2Uv, float2 maskUv, Interpolants i)
{
    float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal(), vd = -viewPos;
    float4 tangent = i.viewTangent(), objectPos = i.texcoord7();
    float2 uv0 = i.texcoord8().xy;
    float gDotV = dot(viewDir, normalize(geomNormal));

    // The UV distortion: a map scrolled by the actor's clock, plus the normal's lean.
    float2 distortXy = sampleMapWith(tex105, uvNoiseSampler, distortionUv).xy * 2.0 - 1.0;
    float2 lean = float2(((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength)) * uvClock() +
                             nvf.x * 3.0,
                         ((mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength)) * uvClock() +
                             nvf.y * 3.0);
    // The view in tangent space, for the bump offsets.
    float3 tanView = tangentView(vd, geomNormal, tangent);
    float invViewLen = rsqrt(dot(tanView, tanView));
    float facing = (exp2(log2(1.0 - gDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
    float bump = mat(BumpHeight) - 0.5;
    float offset2 = bump * (mat(Noise2BumpOffset) * facing), offset1 = bump * (mat(Noise1BumpOffset) * facing);
    float2 uvNoise2 = float2((mat(UVDistortionNoise2Strength) * lean.x + noise2Uv.x) + (offset2 * tanView.x) * invViewLen,
                             (mat(UVDistortionNoise2Strength) * lean.y + noise2Uv.y) - (offset2 * tanView.y) * invViewLen);
    float2 uvNoise1 = float2((mat(UVDistortionNoise1Strength) * lean.x + noise1Uv.x) + (offset1 * tanView.x) * invViewLen,
                             (mat(UVDistortionNoise1Strength) * lean.y + noise1Uv.y) - (offset1 * tanView.y) * invViewLen);
    float alphaNoise = saturate((sampleMapWith(tex98, uvNoiseSampler, uvNoise2).x * mat(AlphaNoiseMultiplier)) *
                                sampleMapWith(tex97, uvNoiseSampler, uvNoise1).x);

    // The pattern, read twice along the view by the leant normal's fresnel.
    bool cylinder = mat(CustomGradientIridescentUVType) == MapUv.BoundsCylinder;
    float2 uvPattern = cylinder ? heroCylinderUv(objectPos.xyz) : uv0;
    float2 uvBump = matTexTransform(D4_MATTEX_BUMP, uvPattern);
    float3 leant = (geomNormal - nvf) * mat(FresnelVertexNormalInfluence) + nvf;
    float leanFresnel = powExp2(1.0 - dot(viewDir, normalize(leant)), mat(IridescentFresnelPower));
    float offsetA = leanFresnel * (mat(BumpHeight) - 0.25), offsetB = leanFresnel * bump;
    float bumpA = sampleMap(tex202, float2((uvBump.x + 0.25) + (offsetA * tanView.x) * invViewLen,
                                          (uvBump.y + 0.25) - (offsetA * tanView.y) * invViewLen)).x;
    float bumpB = sampleMap(tex202, float2((offsetB * tanView.x) * invViewLen + uvBump.x,
                                          uvBump.y - (offsetB * tanView.y) * invViewLen)).x;

    float mask = sampleMap(tex108, maskUv).x;
    float pastQuarter = mask < 0.25 ? 0.0 : 1.0, pastHalf = mask < 0.5 ? 0.0 : 1.0;
    float peakYz = overlaid.y < overlaid.z ? overlaid.z : overlaid.y;
    float peak = exp2(log2(overlaid.x < peakYz ? peakYz : overlaid.x));
    float layer = max((mask < 0.5 ? 0.0 : 0.5) * alphaNoise, peak * pastQuarter + (bumpB + bumpA) * 2.0) * pastHalf;

    // The gradient: a ramp read by the final normal's fresnel and a noise.
    float noise = sampleMap(tex98, matTexTransform(D4_MATTEX_GRADIENT_NOISE, uvPattern)).x * mat(GradientNoiseStrength);
    float shift = mat(GradientShiftStrength) * (powExp2(1.0 - dot(viewDir, nfin), mat(IridescentFresnelPower)) + noise);
    float2 uvGradient = cylinder ? boundsCylinderUv(objectPos) : uv0;
    float grad = sampleMap(tex107, matTexTransform(D4_MATTEX_GRADIENT, uvGradient)).x * pastQuarter;
    float3 ramp = sampleMap(tex89, float2(shift, shift)).xyz * pastQuarter;
    float rampYz = ramp.y < ramp.z ? ramp.z : ramp.y;
    float weight = powExp2(grad, 0.25) * (ramp.x < rampYz ? rampYz : ramp.x);
    float tint = mat(Emissive2ColorMultiplier) * layer;
    s.albedo = overlaid * (tint + (1.0 - mask)) + weight * (ramp - tint * overlaid);
    s.emission = s.emission + powExp2(mat(Emissive2Multiplier) * layer, min(mat(Emissive2Power), 0.0199999996));
}
} // namespace diablo4::actor

/// `_parallax_iridescent`: metal and albedo on 12 and 13, AO on 17's zw and the normal on
/// 14; the detail sets on 18 and 19 (the dye mask on 19's xy); the emissive maps on 15 and 16.
public struct HeroParallax : IHeroVariant
{
    public override static float4 baseUvs(Interpolants i) { return float4(i.texcoord12().xy, i.texcoord13().xy); }
    public override static float4 aoNormalUvs(Interpolants i) { return float4(i.texcoord17().zw, i.texcoord14().xy); }
    public override static float4 detailUvs(Interpolants i) { return i.texcoord18(); }
    public override static float4 detailUvs2(Interpolants i) { return float4(i.texcoord19().zw, i.texcoord19().xy); }
    public override static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord15().xy, i.texcoord16().xy); }
};

/// `hero_opaque_emissiveFlow`: metal and AO on 11, albedo and the normal on 12, the
/// detail sets on 13 and 14 (the dye mask on 14's zw), the emissive map on 15's zw and its
/// colour on 16's zw; the mask distorted by 16's xy; frost on 10's z.
public struct HeroFlowOpaque : IHeroVariant
{
    public override static float4 baseUvs(Interpolants i) { return float4(i.texcoord11().xy, i.texcoord12().xy); }
    public override static float4 aoNormalUvs(Interpolants i) { return float4(i.texcoord11().zw, i.texcoord12().zw); }
    public override static float2 emissiveMaskUv(float4 uv0, Interpolants i)
    {
        return mat(EmissiveDistortion) * (sampleMap(tex106, i.texcoord16().xy).xy * 2.0 - 1.0) + uv0.xy;
    }
    public override static float frostMask(Interpolants i) { return i.texcoord10().z; }
    public override static float4 detailUvs(Interpolants i) { return i.texcoord13(); }
    public override static float4 detailUvs2(Interpolants i) { return i.texcoord14(); }
    public override static float4 emissiveUvs(Interpolants i) { return float4(i.texcoord15().zw, i.texcoord16().zw); }
};

/// The position's angle around one of the bounds' axes and its height along it, the
/// position mirrored through the origin when asked (the bounds are not).
float2 heroCylinderUv(float3 obj)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 lo = actor::boundsMin().xyz, hi = actor::boundsMax().xyz, objTurned = obj;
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
    return float2(angleTurns(y, x), 1.0 - (objTurned.z - lo.z) / (hi.z - lo.z));
}

/// `_parallax_iridescent`: a second, emissive layer where the mask (TEXCOORD17) passes a
/// half: two bump-offset reads of a pattern and the albedo's peak, or a distorted
/// alpha noise; and, past a quarter, a gradient ramp read by a noisy fresnel that tints
/// the albedo by the layer's colour.
public struct HeroParallaxIridescence : IHeroFinish
{
    public static void finish(inout actor::Surface s, float3 overlaid, HeroFinishIn inputs, Interpolants i)
    {
        actor::parallaxIridescence(s, overlaid, inputs.viewVec, inputs.viewNormal, inputs.unitViewNormal, i.texcoord14().zw,
                              i.texcoord12().zw, i.texcoord13().zw, i.texcoord17().xy, i);
    }
};

/// The hero surface laid out as the cloth's, its emission by @p E, then finished by @p X.
public struct HeroSurface<D : IHeroDissolve, L : IHeroVariant, E : IHeroEmissive, X : IHeroFinish> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = L.baseUvs(i), uvB = L.aoNormalUvs(i), uvC = L.detailUvs(i), uvD = L.detailUvs2(i);
        float4 uvE = L.emissiveUvs(i);
        float vertexMask = L.frostMask(i);

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laidLastStepwise(unpackNormal(sampleMap(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uvA.zw).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = L.emissiveMaskUv(uv0, i);
        float emMask = sampleMap(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float emFresnel = actor::fresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float mask = actor::emissiveSharpen(emMask);
        float emMap = sampleMap(tex201, uvE.xy).x * invertBy(emFresnel, E.inverse());

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? E.color(uvE.zw, objectPos, i) : mat(EmissiveColor).xyz;
        float3 base = L.dye(albedoMap, dye);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = E.lay(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? L.packedMetal(dye.tex) : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        // The override colour on the rim before the hit flash too, by the mapped normal's glow.
        float glowBefore = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glowBefore);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        float glow = actor::rimGlow(nvFrostedUnit, height);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         E.sum(E.term(mask, emMap, uvE) * blood.emissionScale(),
                               glowBefore, hit.emission())) /
                             readExposure(tex151, exposureSampler) +
                         glow;
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uvA.zw).w, actor::boundsAngle(objectPos), i);
        HeroFinishIn finishIn;
        finishIn.viewVec = viewVec;
        finishIn.viewNormal = nvFrosted;
        finishIn.unitViewNormal = nvFrostedUnit;
        finishIn.geomNormal = geomNormal;
        finishIn.dyeMaskUv = uvD.zw;
        X.finish(s, lerp(lit, over.xyz, over.w * glow), finishIn, i);
        return s;
    }
};
