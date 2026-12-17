// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The treasure goblins drawn as cloth (`treasure_goblin_gold`, `_gemstone`, `_crafting`
// and `_resplendent`): each lays its own treasure over the albedo, then all finish as
// the monster skin does (the emissive colour, blood, the rim's override colour, the hit
// flash, wetness, the death darkening and the highlight) but for frost.

#include "prelude.slangh"

/// The gold's edge power, the treasure mask's height power and rim power, the blood's
/// roughness, the bag's fall below the bounds and its steepness, the bag's mask gain and
/// the gems' roughness gain.
static const float kGoblinEdgePower = 3.0;
static const float kGoblinHeightPower = 0.3;
static const float kGoblinRimPower = 4.0;
static const float kGoblinBloodRoughness = 0.25;
static const float kGoblinBagDrop = 1.6;
static const float kGoblinBagSteepness = 10.0;
static const float kGoblinBagCurve = 0.88888884;
static const float kGoblinBagMask = 10.0;
static const float kGoblinGemRoughness = 1.5;
/// Crafting: the flow's drift by the vertex colour, the swirl's tiling (u, v), the detail
/// normal's unpacking (x10 less 5, z x5), the lean toward the vertex normal and the shade's
/// power, the sparkle's tiling (u, v), the glints' and the peaks' powers, the glow's power
/// and floor, and the rim's light at most.
static const float kGoblinFlowDrift = 0.3;
static const float kGoblinSwirlTilingU = 4.0;
static const float kGoblinSwirlTilingV = 10.0;
static const float kGoblinDetailScale = 10.0;
static const float kGoblinDetailBias = 5.0;
static const float kGoblinCraftLean = 0.4;
static const float kGoblinSparkleTilingU = 5.0;
static const float kGoblinSparkleTilingV = 10.0;
static const float kGoblinGlintPower = 0.3;
static const float kGoblinPeakPower = 3.5;
static const float kGoblinGlowFloor = 0.1;
static const float kGoblinRimLight = 0.2;
/// Gelatinous: the detail's drift (u, v), the parallax's two depths, the detail's tiling,
/// the normals' blend (2.4 each, z 1.2), the lean of the bent normal.
static const float kGoblinDriftU = 0.1;
static const float kGoblinDriftV = 0.05;
static const float kGoblinParallaxNear = 0.075;
static const float kGoblinParallaxFar = 0.22500001;
static const float kGoblinDetailTiling = 5.0;
static const float kGoblinGelBlend = 2.4;
static const float kGoblinGelBlendZ = 1.2;
/// Resplendent: the fresnel's power, the sheen normal's blend (0.6 each, 1.2 the detail's),
/// the gradient's scale, the upper light's height scale, power and gain, the light's
/// power, the glow's power, and the mask's gains and floor with and without the base colour.
static const float kGoblinFresnelPower = 1.2;
static const float kGoblinSheenBias = 0.6;
static const float kGoblinSheenDetail = 1.2;
static const float kGoblinUpperHeight = 0.3;
static const float kGoblinUpperPower = 3.0;
static const float kGoblinUpperGain = 0.2;
static const float kGoblinLitPower = 0.9;
static const float kGoblinGlowPower = 0.4;
static const float kGoblinMaskGain = 19.9;
static const float kGoblinMaskGainBase = 7.9;
static const float kGoblinMaskFloor = 0.1;
/// Obol: the emissive mask's three quarters over a quarter; the alpha.
static const float kGoblinObolMaskScale = 0.75;
static const float kGoblinObolMaskBase = 0.25;
static const float kGoblinObolAlpha = 0.95;
/// Gold and gemstone: the ramp's gain, and the tint's saturation (scale and floor).
static const float kGoblinRampGain = 1.25;
static const float kGoblinTintSaturation = 0.050000012;
static const float kGoblinTintSaturationFloor = 0.75;

/// What a goblin's treasure hands the finish: its colour, the emissive mask and the metal
/// (before blood).
struct GoblinTreasure
{
    float3 color;
    float mask, metal;
};

/// The view and normals every goblin starts from.
struct GoblinView
{
    float3 viewPos, geomNormal, toEye, viewDir, viewVec, unitGeomNormal, bitangent;
    float4 tangent, objectPos, uv0;
    float3x3 tbn;
    float nDotV;
};

GoblinView goblinView(Interpolants i)
{
    GoblinView view;
    view.viewPos = i.viewPosition();
    view.geomNormal = i.viewNormal();
    view.tangent = i.viewTangent();
    view.objectPos = ObjectLayout.objectPos(i);
    view.uv0 = float4(actor::PixelLayout.uv0(i).xy, actor::PixelLayout.uv0(i).zw);
    view.toEye = -view.viewPos;
    view.viewDir = normalize(view.toEye);
    view.viewVec = normalize(view.viewDir);
    view.unitGeomNormal = normalize(view.geomNormal);
    view.nDotV = dot(view.viewVec, view.unitGeomNormal);
    view.bitangent = cross(view.geomNormal, view.tangent.xyz) * view.tangent.w;
    view.tbn = float3x3(view.tangent.xyz, view.bitangent, view.geomNormal);
    return view;
}

/// The view vector in the tangent frame.
float3 goblinTangentView(GoblinView view) { return tangentView(view.toEye, view.geomNormal, view.tangent); }

/// The finish: the treasure toward the emissive colour, blood, the override colour on
/// the rim, the hit flash and wetness, darker once dead, and the highlight. The roughness
/// is the caller's, times @p wetRough; @p blood is the blood laid over it.
actor::Surface goblinFinish(Interpolants i, GoblinView view, float3 viewNormal, GoblinTreasure treasure,
                            Texture2D<float4> bloodMap,
                            float2 uvEmissive, float2 uvEmissiveColor, float2 uvAo, out float wetRough,
                                out actor::Blood blood)
{
    float flash = actor::hitFlashFresnel(viewNormal, view.geomNormal, view.viewDir);

    float emMap = actor::emissiveMap(uvEmissive, view.nDotV);
    float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(view.objectPos)
                                                        : uvEmissiveColor;
    float emLerp = mat(EmissiveColorLerp) * treasure.mask + emMap;
    float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                     sampleMap(actor::emissiveColorMap, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                     : mat(EmissiveColor).xyz;

    blood = actor::Blood(bloodMap, view.objectPos, mat(BloodinessBias), mat(BloodColor).w);
    actor::HitFlash hit = actor::HitFlash(flash, view.viewPos);
    float metalness = treasure.metal - treasure.metal * blood.cover;
    actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), actor::boundsHeight(view.objectPos)));

    float3 color = lerp(treasure.color, emColor, emLerp);
    color = blood.albedo(color);
    color = rim.over(color);
    actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
    color = hit.over(color) * wet.darkening(metalness);
    float3 highlight = actor::highlight(view.nDotV);
    float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

    actor::Surface s;
    s.albedo = actor::darkenAndHighlight(color, death, highlight);
    wetRough = wet.smoothing(metalness);
    s.roughness = 0.0;
    s.metal = boostedMetal(metalness);
    s.ao = sampleMap(ao, uvAo).x * mat(AOMultiplier);
    s.viewNormal = viewNormal;
    s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) +
                                ((mat(EmissiveTextureMultiplier) * (treasure.mask + emMap)) * mat(EmissiveMultiplier)) *
                                blood.emissionScale());
    s.visible = fadeKept(i);
    s.alpha = 1.0;
    return s;
}

// The gold goblin: the base normal's share over the geometric one; the glints' parallax
// depth, least downward facing, gain and facing power; the gold (red and green, no blue)
// where the surface faces down, less the emissive mask's share of it; the roughness, less
// a quarter under blood.
static const float kGoblinGoldBaseNormal = 0.3;
static const float kGoblinGlintDepth = 0.0075;
static const float kGoblinGlintMinFacing = 0.04;
static const float kGoblinGlintGain = 10.0;
static const float kGoblinGlintFacingPower = 1.3;
static const float2 kGoblinGold = float2(0.835528, 0.409826);
static const float2 kGoblinGoldMasked = float2(0.54671204, 0.306192);
static const float kGoblinGoldRoughness = 0.35;

struct GoblinGoldUvs
{
    float2 albedo, subsurfaceMask, emissive, ao, normal, colorTint, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord12(), albedo, subsurfaceMask);
        split(i.texcoord13(), emissive, ao);
        split(i.texcoord14(), normal, colorTint);
        emissiveColor = i.texcoord14().zw;
    }
};

/// `treasure_goblin_gold`: a gold leaf normal (tex47) bent in toward the silhouette, a
/// gold tint where the surface faces down, glints of a parallaxed noise, and the albedo's
/// brightness where the skin mask (subsurfaceMaskMap, its amount) is; no metal or roughness maps.
public struct GoblinGold : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinGoldUvs uv = GoblinGoldUvs(i);
        GoblinView view = goblinView(i);
        float2 uvAlbedo = uv.albedo;
        float rim = exp2(log2(1.0 - abs(view.nDotV)));
        float edge = powExp2(1.0 - rim, kGoblinEdgePower);

        // The leaf's normal over the base normal (taken toward the geometric one in
        // tangent space), then toward the geometric one again, by the edge.
        float3 leaf = mul(unpackNormal(sampleMap(actor::leafNormalMap, uvAlbedo).xy), view.tbn);
        float3 blend = (unpackNormal(sampleMap(normal, uv.normal).xy) - view.geomNormal) *
                       kGoblinGoldBaseNormal +
                       view.geomNormal;
        float3 n = normalize((leaf - blend) * edge + blend);
        float3 viewNormal = mul(((n - view.geomNormal) * edge + view.geomNormal) * view.geomNormal, view.tbn);

        // Where the surface faces down, by the blended and the geometric normals.
        float down = dot(float3(0.0, -1.0, 0.0), blend);
        float downSq = down * down;
        float under = exp2(log2(1.0 - abs(dot(float3(0.0, -1.0, 0.0), view.unitGeomNormal))));
        float emMask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? view.uv0.zw :
                                 view.uv0.xy).x;
        float underMask = saturate(emMask * under);

        // Glints: a noise times itself parallaxed along the view.
        float2 uvGlint = uvAlbedo * 2.0;
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float2 uvParallax = float2(uvGlint.x - (tanView.x * kGoblinGlintDepth) * invViewLen,
                                   (tanView.y * kGoblinGlintDepth) * invViewLen + uvGlint.y);
        float facingDown = min(max(downSq, kGoblinGlintMinFacing), 1.0);
        float glint = ((sampleMap(actor::glintMap, uvGlint).x * kGoblinGlintGain) *
                       sampleMap(actor::glintMap, uvParallax).x) *
                      powExp2(facingDown, kGoblinGlintFacingPower);

        float2 gold = (kGoblinGold - underMask * kGoblinGoldMasked) * saturate(under);
        float3 tint = sampleMap(actor::colorTintMap, uv.colorTint).xyz;
        float3 tinted = float3((tint.x - gold.x) * downSq + gold.x, (tint.y - gold.y) * downSq + gold.y, tint.z *
                               downSq);
        float3 hsv = rgbToHsv(tinted);
        float3 albedoMap = sampleMap(albedo, uvAlbedo).xyz;
        float peak = albedoMap.y < albedoMap.z ? albedoMap.z : albedoMap.y;
        peak = albedoMap.x < peak ? peak : albedoMap.x;
        float skin = (sampleMap(subsurfaceMaskMap, uv.subsurfaceMask).x - 1.0) * mat(SkinMaskAmount) + 1.0;

        GoblinTreasure treasure;
        treasure.color = lerp(hsvToRgb(float3(hsv.x, hsv.y, (hsv.z - peak) * skin + peak)), tint, saturate(glint));
        treasure.mask = powExp2(view.objectPos.z / (actor::boundsMax().z - actor::boundsMin().z), kGoblinHeightPower) *
                        ((glint + facingDown) + (emMask * 2.0) * powExp2(rim, kGoblinRimPower));
        treasure.metal = skin;
        float wetRough;
        actor::Blood blood;
        actor::Surface s = goblinFinish(i, view, viewNormal, treasure, actor::bloodMap, uv.emissive,
                                        uv.emissiveColor, uv.ao,
                                        wetRough, blood);
        s.roughness = wetRough * (kGoblinGoldRoughness - blood.cover * kGoblinBloodRoughness);
        return s;
    }
};

struct GoblinGemstoneUvs
{
    float2 metal, gemNormal, albedo, gemRoughness, ao, gemNoise, normal, emissive, bagColor, emissiveColor;
    float2 bagPattern;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord12(), metal, gemNormal);
        split(i.texcoord13(), albedo, gemRoughness);
        split(i.texcoord14(), ao, gemNoise);
        split(i.texcoord15(), normal, emissive);
        split(i.texcoord16(), bagColor, bagPattern);
        emissiveColor = i.texcoord16().xy;
    }
};

/// `treasure_goblin_gemstone`: gems where a biased noise (tex98) is, each its own normal
/// (tex48), roughness (tex113) and colour (tex13, its hue turned); a bag's colour map and
/// glow toward the bottom of the bounds where the goblin is the bag.
public struct GoblinGemstone : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinGemstoneUvs uv = GoblinGemstoneUvs(i);
        GoblinView view = goblinView(i);
        float noise = sampleMap(actor::gemNoiseMap, uv.gemNoise).x;
        float gem = noise / ((1.0 / mat(GoblinNoiseBias) - 2.0) * (1.0 - noise) + 1.0);

        float3 n = lerp(unpackNormal(sampleMap(normal, uv.normal).xy),
                        unpackNormal(sampleMap(actor::gemNormalMap, uv.gemNormal).xy), gem);
        float3 viewNormal = mul(n, view.tbn);

        // The bag: a steep falloff from above the bounds' top to below their bottom.
        float range = actor::boundsMax().z - actor::boundsMin().z;
        float fall = saturate((view.objectPos.z - (range * 0.5 + actor::boundsMax().z)) /
                              ((actor::boundsMin().z - kGoblinBagDrop) - actor::boundsMax().z));
        float steep = powExp2(smoothCurve(fall), kGoblinBagSteepness);
        float bag = matOn(GoblinIsBag) ? steep / (1.0 - (1.0 - steep) * kGoblinBagCurve) : 0.0;

        float3 bagColor = sampleMap(actor::bagColorMap, uv.bagColor).xyz;
        float3 hsv = rgbToHsv(sampleMap(actor::bagPatternMap, uv.bagPattern).xyz);
        float3 gemColor = hsvToRgb(float3(hsv.x + mat(GoblinColorHueShift), hsv.y, hsv.z));
        float emMask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? view.uv0.zw :
                                 view.uv0.xy).x;

        GoblinTreasure treasure;
        treasure.color = lerp(lerp(sampleMap(albedo, uv.albedo).xyz, gemColor, gem), bagColor, bag);
        treasure.mask = emMask + (bag * kGoblinBagMask) * bagColor.y;
        treasure.metal = sampleMap(metal, uv.metal).x;
        float wetRough;
        actor::Blood blood;
        actor::Surface s = goblinFinish(i, view, viewNormal, treasure, actor::bloodMap, uv.emissive,
                                        uv.emissiveColor, uv.ao,
                                        wetRough, blood);
        float rough = lerp(sampleMap(roughness, view.uv0.xy).x, sampleMap(actor::gemRoughnessMap, uv.gemRoughness).x,
                           gem) * kGoblinGemRoughness;
        s.roughness = wetRough * blood.roughness(rough);
        return s;
    }
};

// The crafting goblin: the flow's drift; the swirl's scrolls along the cylinder (v and u)
// and warp; the detail normal's drift; the green the glints shift, the
// gold its peaks are lit to, and the glow's colour.
static const float kGoblinFlowSpeed = -0.005;
static const float kGoblinSwirlVSpeed = 0.012;
static const float kGoblinSwirlUSpeed = 0.05;
static const float kGoblinSwirlWarp = 0.7;
static const float kGoblinDetailSpeed = 0.01;
static const float3 kGoblinCraftGreen = float3(0.039947, 0.108711, 0.000367);
static const float3 kGoblinCraftGlintShift = float3(-0.038745, -0.100338, 0.00012600003);
static const float2 kGoblinCraftPeakGold = float2(0.24450499, 0.47083598);
static const float3 kGoblinCraftGlow = float3(0.715466, 1.0, 0.031551);

struct GoblinCraftingUvs
{
    float2 swirl, metal, albedo, drift, emissive, ao, normal, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        swirl = i.texcoord10().xy;
        split(i.texcoord11(), metal, albedo);
        drift = i.texcoord11().zw;
        split(i.texcoord12(), emissive, ao);
        split(i.texcoord13(), normal, emissiveColor);
    }
};

/// `treasure_goblin_crafting`: crafting stuff swirling around the cylinder (tex159, read
/// three times along a flow, flowMap), its own detail normal (tex52) over the base one, a
/// green over the albedo by overlay, lit gold on the swirl's peaks; the blood map is tex160.
public struct GoblinCrafting : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinCraftingUvs uv = GoblinCraftingUvs(i);
        GoblinView view = goblinView(i);
        float2 cyl = heroCylinderUv(view.objectPos.xyz);
        float folded = seamlessTurns(cyl.x);
        float2 grad = float2(folded, cyl.y);
        float2 gradX = ddxCoarse(grad), gradY = ddyCoarse(grad);

        float time = scene::time(), scroll = actor::frostScroll();
        float2 flow = sampleMap(flowMap, float2(time * kGoblinFlowSpeed + uv.drift.x * kGoblinFlowDrift,
                                             time * kGoblinFlowSpeed + uv.drift.y * kGoblinFlowDrift)).xy;
        float warp = actor::swirlMap.SampleGrad(d4Sampler0, cyl * 2.0, gradX, gradY).x * kGoblinSwirlWarp;
        float vScroll = (cyl.y + time * kGoblinSwirlVSpeed) + scroll;
        float uScroll = (cyl.x + time * kGoblinSwirlUSpeed) + scroll;
        float2 distort = float2((uv.drift.x - 0.5) + flow.x, (uv.drift.y - 0.5) + flow.y);
        float2 uvSwirl = float2((((uScroll * kGoblinSwirlTilingU) + uv.swirl.x * 0.5) + distort.x) + warp,
                                (((vScroll * kGoblinSwirlTilingV) + uv.swirl.y * 0.5) + distort.y) + warp);
        float swirl = actor::swirlMap.SampleGrad(d4Sampler0, uvSwirl, gradX, gradY).x;
        float2 uvDetail = float2(((time * kGoblinDetailSpeed + cyl.x) + scroll) + warp,
                                 ((time * kGoblinDetailSpeed + cyl.y) + scroll) + warp);

        // The detail normal over the base one (whiteout), taken in by the swirl.
        float3 baseN = unpackNormal(sampleMap(normal, uv.normal).xy);
        float4 detailMap = sampleMap(actor::detailMap, uvDetail);
        float2 detailXy = toSigned(detailMap.xy);
        // The detail normal at five times its strength (x and y unpacked to -5..5).
        float3 detailN = float3(detailMap.x * kGoblinDetailScale - kGoblinDetailBias, detailMap.y * kGoblinDetailScale -
                                kGoblinDetailBias, (normalZ(detailXy) - 1.0) * kGoblinDetailBias + 1.0);
        float3 whiteout =
            normalize(float3(detailN.z * baseN.x + detailN.x * baseN.z, detailN.z * baseN.y + detailN.y * baseN.z,
                                           detailN.z * baseN.z));
        float3 viewNormal = mul((whiteout - baseN) * clamp(swirl * 2.0 + 1.0, 0.0, 1.0) + baseN, view.tbn);
        float3 nvBase = mul(baseN, view.tbn);
        float3 leant = (nvBase - view.geomNormal) * kGoblinCraftLean + view.geomNormal;
        float shade = powExp2(1.0 - abs(dot(view.viewVec, normalize(leant))), kGoblinCraftLean);
        float invShade = 1.0 - shade;

        float sparkle = actor::swirlMap.SampleGrad(d4Sampler0,
                                                   float2(((vScroll * kGoblinSparkleTilingU) + uScroll) + distort.x,
                                                          distort.y + vScroll * kGoblinSparkleTilingV),
                                          gradX, gradY).x;
        float glints = saturate(powExp2(sparkle, kGoblinGlintPower) * exp2(log2(invShade)));
        float peaks = clamp(powExp2(swirl, kGoblinPeakPower), 0.0, 1.0);
        float3 glintShift = glints * kGoblinCraftGlintShift;
        float3 green = glintShift + kGoblinCraftGreen;
        float3 lit = float3(peaks * (kGoblinCraftPeakGold.x - glintShift.x) + green.x,
                            peaks * (kGoblinCraftPeakGold.y - glintShift.y) + green.y, green.z - peaks * green.z);

        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        float3 overlay;
        overlay.x = lit.x > 0.5 ? 1.0 - ((1.0 - lit.x) * 2.0) * (1.0 - albedoMap.x) : (lit.x * 2.0) * albedoMap.x;
        overlay.y = lit.y > 0.5 ? 1.0 - ((1.0 - lit.y) * 2.0) * (1.0 - albedoMap.y) : (lit.y * 2.0) * albedoMap.y;
        overlay.z = lit.z > 0.5 ? 1.0 - ((1.0 - lit.z) * 2.0) * (1.0 - albedoMap.z) : (lit.z * 2.0) * albedoMap.z;

        float glow = saturate(swirl * 2.0) * clamp(powExp2(invShade, kGoblinGlintPower), kGoblinGlowFloor, 1.0);
        float rim = shade * (swirl * 2.0);
        float3 plain = ((lit - overlay) + glow * (kGoblinCraftGlow - lit)) * glints + overlay;
        float3 dyed = saturate(rim) * (albedoMap * green - overlay) + overlay;
        float3 based = clamp(rim * rim, 0.0, kGoblinRimLight) * (lit - dyed) + dyed;

        GoblinTreasure treasure;
        treasure.color = matOn(UseBaseGoblinColor) ? based : plain;
        treasure.mask = glow * shade;
        treasure.metal = sampleMap(metal, uv.metal).x;
        float wetRough;
        actor::Blood blood;
        actor::Surface s = goblinFinish(i, view, viewNormal, treasure, actor::bloodMap2, uv.emissive,
                                        uv.emissiveColor, uv.ao,
                                        wetRough, blood);
        s.roughness = wetRough * blood.roughness(sampleMap(roughness, view.uv0.xy).x);
        return s;
    }
};

// The resplendent goblin's sky, from the top of the bounds to their bottom, each colour
// faded by the base normal's fresnel; and its fixed light, (1, 0, 3) normalised in the
// object's frame.
static const float3 kGoblinSkyTop = float3(0.476177, 0.042987, 0.84337);
static const float3 kGoblinSkyTopFade = float3(0.439148, 0.039684, 0.75185204);
static const float3 kGoblinSkyBottom = float3(0.965815, 0.329729, 1.0);
static const float3 kGoblinSkyBottomFade = float3(0.726987, 0.31366098, 0.55767703);
static const float3 kGoblinLight = float3(0.31622776, 0.0, 0.94868326);

struct GoblinResplendentUvs
{
    float2 metal, albedo, noise1, ao, noise2, normal, distortion, emissive, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord11(), metal, albedo);
        noise1 = i.texcoord12().xy;
        split(i.texcoord13(), ao, noise2);
        split(i.texcoord14(), normal, distortion);
        emissive = i.texcoord15().xy;
        emissiveColor = i.texcoord16().zw;
    }
};

/// `treasure_goblin_resplendent`: the parallax iridescence's pieces (a distorted alpha
/// noise, two bump-offset reads of a pattern, a gradient ramp by a noisy fresnel) as a
/// jewelled layer on the albedo, under a sky by height and a fixed light, over a gradient
/// (tex90) read by a sheen; two parallaxed detail normals (tex48 drifting, tex49) on the
/// base one.
public struct GoblinResplendent : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinResplendentUvs uv = GoblinResplendentUvs(i);
        GoblinView view = goblinView(i);
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));

        // Two detail normals read along the view, the first drifting unless the base colour is used.
        float2 drift = float2(scene::time() * -kGoblinDriftU, scene::time() * -kGoblinDriftV);
        float2 uvDetail1 = matTexTransform(D4_MATTEX_GOBLIN_DETAIL,
                                             float2(view.uv0.x - (tanView.x * kGoblinParallaxNear) * invViewLen,
                                                    (tanView.y * kGoblinParallaxNear) * invViewLen + view.uv0.y));
        float2 uvDetail2 = matTexTransform(D4_MATTEX_GOBLIN_DETAIL,
                                             float2(view.uv0.x - (tanView.x * kGoblinParallaxFar) * invViewLen,
                                                    (tanView.y * kGoblinParallaxFar) * invViewLen + view.uv0.y));
        float4 detailMap1 = sampleMap(actor::detail1Map,
                                      float2((drift.x - mat(UseBaseGoblinColor) * drift.x) + uvDetail1.x *
                                             kGoblinDetailTiling,
                                                   (drift.y - mat(UseBaseGoblinColor) * drift.y) + uvDetail1.y *
                                                       kGoblinDetailTiling));
        float4 detailMap2 = sampleMap(actor::detail2Map, uvDetail2);
        float2 detail1 = toSigned(detailMap1.xy), detail2 = toSigned(detailMap2.xy);
        float detailZ1 = normalZ(detail1);
        float detailZ2 = normalZ(detail2);
        float3 nvBase = mul(unpackNormal(sampleMap(normal, uv.normal).xy), view.tbn);
        float3 base = (nvBase - view.geomNormal) * 0.5 + view.geomNormal;
        float3 n = normalize(float3((base.x - kGoblinGelBlend) + (detailMap2.x + detailMap1.x) * kGoblinGelBlend,
                                    (base.y - kGoblinGelBlend) + (detailMap2.y + detailMap1.y) * kGoblinGelBlend,
                                    (base.z + 2.0) + ((detailZ1 - 2.0) + detailZ2) * kGoblinGelBlendZ));
        float3 viewNormal = mul(n, view.tbn);

        // The jewels: the parallax iridescence's distortion, alpha noise and bumps.
        float2 distortXy = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, uv.distortion).xy);
        float2 lean = float2(((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength)) *
                             actor::uvClock() +
                                 viewNormal.x * kParallaxLean,
                             ((mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength)) *
                                 actor::uvClock() +
                                 viewNormal.y * kParallaxLean);
        float facing = (exp2(log2(1.0 - view.nDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
        float bump = mat(BumpHeight) - 0.5;
        float offset2 = bump * (mat(Noise2BumpOffset) * facing), offset1 = bump * (mat(Noise1BumpOffset) * facing);
        float2 uvNoise2 = float2((mat(UVDistortionNoise2Strength) * lean.x + uv.noise2.x) +
                                     (offset2 * tanView.x) * invViewLen,
                                 (mat(UVDistortionNoise2Strength) * lean.y + uv.noise2.y) -
                                     (offset2 * tanView.y) * invViewLen);
        float2 uvNoise1 = float2((mat(UVDistortionNoise1Strength) * lean.x + uv.noise1.x) +
                                     (offset1 * tanView.x) * invViewLen,
                                 (mat(UVDistortionNoise1Strength) * lean.y + uv.noise1.y) -
                                     (offset1 * tanView.y) * invViewLen);
        float alphaNoise =
            saturate((sampleMapWith(actor::alphaNoise2Map, uvNoiseSampler, uvNoise2).x * mat(AlphaNoiseMultiplier)) *
                                    sampleMapWith(actor::alphaNoise1Map, uvNoiseSampler, uvNoise1).x);
        bool cylinder = mat(CustomGradientIridescentUVType) == MapUv.BoundsCylinder;
        float2 uvPattern = cylinder ? heroCylinderUv(view.objectPos.xyz) : view.uv0.xy;
        float2 uvGradient = cylinder ? actor::boundsCylinderUv(view.objectPos) : view.uv0.xy;
        float2 uvBump = matTexTransform(D4_MATTEX_BUMP, uvPattern);
        float3 leant = (view.geomNormal - viewNormal) * mat(FresnelVertexNormalInfluence) + viewNormal;
        float leanFresnel = powExp2(1.0 - dot(view.viewVec, normalize(leant)), mat(IridescentFresnelPower));
        float offsetA = leanFresnel * (mat(BumpHeight) - kParallaxBumpBias), offsetB = leanFresnel * bump;
        float bumpA = sampleMap(actor::parallaxBumpMap,
                                float2((uvBump.x + kParallaxBumpBias) + (offsetA * tanView.x) * invViewLen,
                                              (uvBump.y + kParallaxBumpBias) - (offsetA * tanView.y) * invViewLen)).x;
        float bumpB = sampleMap(actor::parallaxBumpMap, float2((offsetB * tanView.x) * invViewLen + uvBump.x,
                                              uvBump.y - (offsetB * tanView.y) * invViewLen)).x;
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        float peakYz = albedoMap.y < albedoMap.z ? albedoMap.z : albedoMap.y;
        float peak = exp2(log2(albedoMap.x < peakYz ? peakYz : albedoMap.x));
        float layer = max(alphaNoise * 0.5, peak + (bumpB + bumpA) * 2.0);

        // The gradient ramp by the final normal's fresnel and a noise, over the tinted albedo.
        float3 unitViewNormal = normalize(viewNormal);
        float nvDotV = dot(view.viewVec, unitViewNormal);
        float noise = sampleMap(actor::gradientNoiseMap, matTexTransform(D4_MATTEX_GRADIENT_NOISE, uvPattern)).x *
                      mat(GradientNoiseStrength);
        float shift = mat(GradientShiftStrength) * (powExp2(1.0 - nvDotV, mat(IridescentFresnelPower)) + noise);
        float grad = sampleMap(actor::gradientMap, matTexTransform(D4_MATTEX_GRADIENT, uvGradient)).x;
        float3 ramp = sampleMap(actor::colorRampMap, float2(shift, shift)).xyz;
        float rampYz = ramp.y < ramp.z ? ramp.z : ramp.y;
        float weight = powExp2(grad, kParallaxGradientPower) * (ramp.x < rampYz ? rampYz : ramp.x);
        float3 tinted = (mat(Emissive2ColorMultiplier) * layer) * albedoMap;
        float3 jewel = weight * (ramp - tinted) + tinted;

        // A sky by height and the base normal's facing, where the fresnel is; then the metal.
        float height = 1.0 - view.objectPos.z / (actor::boundsMax().z - actor::boundsMin().z);
        float skyFresnel = exp2(log2(1.0 - abs(dot(view.viewVec, normalize(base)))));
        float3 top = kGoblinSkyTop - skyFresnel * kGoblinSkyTopFade;
        float3 bottom = kGoblinSkyBottom - skyFresnel * kGoblinSkyBottomFade;
        float3 sky = (top - bottom) * height + bottom;
        float fresnel = actor::fresnel(nvDotV, mat(FresnelDoubleSided), 0.5, kGoblinFresnelPower);
        float3 shaded = (sky * jewel - jewel) * fresnel + jewel;
        float metalMap = sampleMap(metal, uv.metal).x;
        float3 metalMix = metalMap * (albedoMap - shaded) + shaded;

        // A fixed light, (1, 0, 3) of the object's frame, in view space; the gradient by a sheen.
        float3x4 worldMat = draw::world();
        float3 lightWorld = float3(mad(worldMat[0].z, kGoblinLight.z, worldMat[0].x * kGoblinLight.x),
                                   mad(worldMat[1].z, kGoblinLight.z, worldMat[1].x * kGoblinLight.x),
                                   mad(worldMat[2].z, kGoblinLight.z, worldMat[2].x * kGoblinLight.x));
        float4x4 viewMat = scene::view();
        float3 light =
            float3(mad(viewMat[0].z, lightWorld.z, mad(viewMat[0].y, lightWorld.y, viewMat[0].x * lightWorld.x)),
                              mad(viewMat[1].z, lightWorld.z,
                                  mad(viewMat[1].y, lightWorld.y, viewMat[1].x * lightWorld.x)),
                              mad(viewMat[2].z, lightWorld.z,
                                  mad(viewMat[2].y, lightWorld.y, viewMat[2].x * lightWorld.x)));
        float nDotL = dot(light, view.geomNormal);
        float3 halfway = normalize((view.viewDir - light) * 0.5 + light);
        float3 sheenN =
            normalize(normalize(float3((base.x - kGoblinSheenBias) + detailMap1.x * kGoblinSheenDetail,
                                       (base.y - kGoblinSheenBias) + detailMap1.y * kGoblinSheenDetail,
                                                   (base.z + 0.5) + (detailZ1 - 1.0) * kGoblinSheenBias)));
        float sheen = exp2(log2(1.0 - dot(halfway, sheenN)));
        float gradU = (sheen +
                       sampleMap(actor::gradientNoiseMap, matTexTransform(D4_MATTEX_GRADIENT_NOISE, uvGradient)).x) *
                      kGoblinSheenBias;
        float3 gradient = sampleMap(actor::sheenGradientMap, float2(gradU, gradU)).xyz;
        float upper = saturate(powExp2((1.0 - fresnel) + height * kGoblinUpperHeight, kGoblinUpperPower) *
                               kGoblinUpperGain);
        float lit = max(upper, powExp2(nDotL, kGoblinLitPower) * fresnel);
        float glow = clamp(saturate(upper * powExp2(nDotL, kGoblinGlowPower)), 0.0, 1.0);

        GoblinTreasure treasure;
        treasure.color = saturate(lit) * (metalMix - gradient) + gradient;
        treasure.mask = lerp(glow * kGoblinMaskGain + kGoblinMaskFloor, glow * kGoblinMaskGainBase + kGoblinMaskFloor,
                             mat(UseBaseGoblinColor));
        treasure.metal = metalMap;
        float wetRough;
        actor::Blood blood;
        actor::Surface s = goblinFinish(i, view, viewNormal, treasure, actor::bloodMap, uv.emissive,
                                        uv.emissiveColor, uv.ao,
                                        wetRough, blood);
        s.roughness = wetRough * blood.roughness(sampleMap(roughness, view.uv0.xy).x);
        return s;
    }
};

/// The jelly goblins' translucency: the hero colour by its intensity (at least the
/// minimum brightness) and a mask (emissiveMaskMap); always on.
float3 goblinJellyTranslucency(float2 uvMask)
{
    float amount = saturate(max(mat(TranslucencyIntensity), mat(TranslucencyMinimumBrightness))) *
                   (sampleMap(emissiveMaskMap, uvMask).x * kGoblinObolMaskScale + kGoblinObolMaskBase);
    return mat(TranslucencyColorHero).xyz * amount;
}

struct GoblinObolTranslucencyUvs
{
    [ForceInline] static float2 mask(Interpolants i) { return i.texcoord13().zw; }
};

public struct GoblinObolTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i) { return goblinJellyTranslucency(GoblinObolTranslucencyUvs.mask(i)); }
};

/// The jelly goblins' finish: blood on the colour, the hit flash, the vertex colour,
/// wetness, a grey coat, darker once dead, the highlight, then the override colour on the
/// rim; @p flashNormal is the normal the hit flash's fresnel takes, @p emission the emission before
/// blood dims it. The coat roughens and unmetals too; no dither, the alpha 0.95.
actor::Surface goblinJellyFinish(Interpolants i, GoblinView view, float3 flashNormal, float3 viewNormal, float3 color,
                                 float emission,
                                 float metalMap, actor::Frost coat, float2 uvAo)
{
    float flash = actor::hitFlashFresnel(flashNormal, view.geomNormal, view.viewDir);

    actor::Blood blood = actor::Blood(actor::bloodMap, view.objectPos, mat(BloodinessBias), mat(BloodColor).w);
    actor::HitFlash hit = actor::HitFlash(flash, view.viewPos);
    float metalness = metalMap - metalMap * blood.cover;
    actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), actor::boundsHeight(view.objectPos)));

    color = blood.albedo(color);
    actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
    color = hit.over(color);
    color = matOn(UseVertexColor) ? color * ((i.color0().xyz - 1.0) * mat(VertexColorInfluence) + 1.0) : color;
    color = coat.albedo(color * wet.darkening(metalness));
    float3 highlight = actor::highlight(view.nDotV);
    float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

    actor::Surface s;
    s.albedo = rim.over(actor::darkenAndHighlight(color, death, highlight));
    float wetRough = wet.smoothing(metalness);
    s.roughness = coat.roughness(blood.roughness(sampleMap(roughness, view.uv0.xy).x) * wetRough);
    s.metal = coat.metal(metalness);
    s.ao = sampleMap(ao, uvAo).x * mat(AOMultiplier);
    s.viewNormal = viewNormal;
    s.emission = actor::emitted(highlight, emission * blood.emissionScale() + hit.emission()) + rim.glow;
    s.visible = true;
    s.alpha = kGoblinObolAlpha;
    return s;
}

/// The jelly goblins' crust: a grey coat by the actor's state (CBActor 61.y) where the
/// vertex mask (TEXCOORD10.z) and the cavity (the AO's) leave specks (tex46) toward the
/// top; with it a bumpier normal (tex49 by the position).
struct GoblinCrust
{
    actor::Frost coat;
    float3 n;
};

struct GoblinCrustUvs
{
    float vertexMask;
    [ForceInline] __init(Interpolants i) { vertexMask = i.texcoord10().z; }
};

GoblinCrust goblinCrust(Interpolants i, GoblinView view, float2 baseRaw, float2 baseXy, float baseZ, float ao)
{
    GoblinCrustUvs uv = GoblinCrustUvs(i);
    float vertexMask = uv.vertexMask;
    float edge = powExp2(saturate((saturate(vertexMask) - kFrostHighStart) * 2.0), kFrostHighPower);
    float cavity = saturate(1.0 - powExp2(ao, kFrostCavityPower));
    float low = saturate((vertexMask - kFrostLowStart) * 2.0);
    float speck = low * sampleMap(actor::frostNoiseMap, view.objectPos.xy * kFrostFineTiling).x;
    float crust = sampleMap(actor::frostNoiseMap, view.objectPos.xy * kFrostCoarseTiling).x *
                  saturate(cavity * edge + edge) + (low * kFrostFineWeight) * (speck * speck);
    float top = saturate(powExp2(actor::boundsAt(view.objectPos, 2) * kFrostHeightScale, kFrostHeightPower));
    float scroll = actor::frostScroll();
    float flake = sampleMap(actor::frostNoiseMap, float2(mad(view.uv0.x, 2.0, scroll), mad(view.uv0.y, 2.0, scroll))).x;

    GoblinCrust o;
    o.coat = actor::Frost(actor::surfaceState().y * saturate((flake * crust) * top));
    o.n = o.coat.normalFromRaw(baseRaw, baseXy, baseZ, view.objectPos);
    return o;
}

struct GoblinObolUvs
{
    float2 metal, ao, noise2, normal, noise1, emissive, distortion, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord11(), metal, ao);
        split(i.texcoord12(), noise2, normal);
        noise1 = i.texcoord13().xy;
        split(i.texcoord14(), emissive, distortion);
        emissiveColor = i.texcoord15().xy;
    }
};

/// `treasure_goblin_obol`: a ramp (tex89) read by two distorted, bump-offset noises (tex100,
/// tex99) and a fresnel, as albedo and emissive mask, under the crust; translucent.
public struct GoblinObol : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinObolUvs uv = GoblinObolUvs(i);
        GoblinView view = goblinView(i);
        float2 cyl = actor::boundsCylinderUv(view.objectPos);
        bool own = mat(FlowGemUVMethod) == GemUv.UvSets;
        float2 distortXy = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler,
                                        matTexTransform(D4_MATTEX_GOBLIN_DISTORTION,
                                                          own ? uv.distortion : cyl)).xy);
        float2 lean = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                             (mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength));
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float offset1 = bump * mat(Noise1BumpOffset), offset2 = mat(Noise2BumpOffset) * bump;
        float2 uv1 = own ? uv.noise1 : cyl;
        float4 row0 = gMatTex[D4_MATTEX_GOBLIN_NOISE1], row1 = gMatTex[D4_MATTEX_GOBLIN_NOISE1 + 1];
        float2 uvNoise1 =
            float2(((row0.w + mat(UVDistortionNoise4Strength) * lean.x) + mad(row0.y, uv1.y, row0.x * uv1.x)) +
                                     (offset1 * tanView.x) * invViewLen,
                                 ((row1.w + mat(UVDistortionNoise4Strength) * lean.y) +
                                  mad(row1.y, uv1.y, row1.x * uv1.x)) -
                                     (offset1 * tanView.y) * invViewLen);
        float2 uv2 = matTexTransform(D4_MATTEX_GOBLIN_NOISE2, own ? uv.noise2 : cyl);
        float2 uvNoise2 = float2((uv2.x + mat(UVDistortionNoise3Strength) * lean.x) + (offset2 * tanView.x) *
                                 invViewLen,
                                 (uv2.y + mat(UVDistortionNoise3Strength) * lean.y) - (offset2 * tanView.y) *
                                     invViewLen);
        float noise = saturate(mat(AlphaNoiseMultiplier) *
                               (sampleMapWith(actor::alphaNoise3Map, uvNoiseSampler, uvNoise2).x +
                                                             sampleMapWith(actor::alphaNoise4Map, uvNoiseSampler,
                                                                           uvNoise1).x));
        float fresColor =
            saturate(saturate(powExp2(1.0 - view.nDotV, mat(FresnelPowerColor)) * mat(FresnelSlopeColor)) +
                                   mat(FresnelBias));
        float rampAt = noise + fresColor;
        float3 ramp = sampleMapWith(actor::colorRampMap, rampSampler, float2(rampAt, rampAt)).xyz;

        float4 normalMap = sampleMap(normal, uv.normal);
        float2 baseRaw = normalMap.xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 nvBase = mul(float3(baseXy, baseZ), view.tbn);
        GoblinCrust crust = goblinCrust(i, view, baseRaw, baseXy, baseZ, sampleMap(ao, uv.ao).x);
        float3 viewNormal = mul(crust.n, view.tbn);

        // The emissive map by its fresnel, and the emissive colour.
        float mask = mat(Emissive) * saturate(rampAt);
        float emMap = actor::emissiveMap(uv.emissive, view.nDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? cyl : uv.emissiveColor;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         sampleMap(actor::emissiveColorMap, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        return goblinJellyFinish(i, view, nvBase, viewNormal,
                                 lerp(ramp, emColor, mat(EmissiveColorLerp) * mask + emMap),
                                 (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier),
                                 sampleMap(metal, uv.metal).x, crust.coat, uv.ao);
    }
};

struct GoblinGelatinousTranslucencyUvs
{
    [ForceInline] static float2 mask(Interpolants i) { return i.texcoord14().xy; }
};

public struct GoblinGelatinousTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i) { return goblinJellyTranslucency(GoblinGelatinousTranslucencyUvs.mask(i)); }
};

struct GoblinGelatinousUvs
{
    float2 metal, albedo, ao, noise2, normal, noise1, distortion;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord11(), metal, albedo);
        split(i.texcoord12(), ao, noise2);
        split(i.texcoord13(), normal, noise1);
        distortion = i.texcoord14().zw;
    }
};

/// `treasure_goblin_gelatinous`: a ramp (tex89) read by two distorted, bump-offset noises
/// (tex100, tex99) off the fresnel and a fresnel of the normal, plus the albedo's colour
/// turned to a hue, under the crust; the ramp's place is the emissive mask; translucent.
public struct GoblinGelatinous : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinGelatinousUvs uv = GoblinGelatinousUvs(i);
        GoblinView view = goblinView(i);
        float2 cyl = actor::boundsCylinderUv(view.objectPos);
        bool own = mat(FlowGemUVMethod) == GemUv.UvSets;
        float2 distortXy = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler,
                                        matTexTransform(D4_MATTEX_GOBLIN_DISTORTION,
                                                          own ? uv.distortion : cyl)).xy);
        float2 lean = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                             (mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength));
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float offset1 = bump * mat(Noise1BumpOffset), offset2 = mat(Noise2BumpOffset) * bump;
        float2 uv1 = own ? uv.noise1 : cyl, uv2 = own ? uv.noise2 : cyl;
        float2 uvNoise1 = float2((uv1.x + mat(UVDistortionNoise4Strength) * lean.x) + (offset1 * tanView.x) *
                                 invViewLen,
                                 (uv1.y + mat(UVDistortionNoise4Strength) * lean.y) - (offset1 * tanView.y) *
                                     invViewLen);
        float2 uvNoise2 = float2((uv2.x + mat(UVDistortionNoise3Strength) * lean.x) + (offset2 * tanView.x) *
                                 invViewLen,
                                 (uv2.y + mat(UVDistortionNoise3Strength) * lean.y) - (offset2 * tanView.y) *
                                     invViewLen);
        float noise = saturate(mat(AlphaNoiseMultiplier) *
                               (sampleMapWith(actor::alphaNoise3Map, uvNoiseSampler, uvNoise2).x +
                                                             sampleMapWith(actor::alphaNoise4Map, uvNoiseSampler,
                                                                           uvNoise1).x));
        float fresColor = saturate(powExp2(1.0 - view.nDotV, mat(FresnelPowerColor)) * mat(FresnelSlopeColor));

        float4 normalMap = sampleMap(normal, uv.normal);
        float2 baseRaw = normalMap.xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 nvBase = mul(float3(baseXy, baseZ), view.tbn);
        float3 leant = (view.geomNormal - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = actor::fresnel(dot(view.viewVec, normalize(leant)), mat(FresnelDoubleSided), mat(FresnelPower),
                                       mat(FresnelSlope));
        float rampAt = saturate((noise - noise * fresColor) * kGoblinRampGain) + fresnel;
        float3 ramp = sampleMapWith(actor::colorRampMap, rampSampler, float2(rampAt, rampAt)).xyz;

        // The albedo's saturation and peak, at the material's hue.
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        bool zAboveY = albedoMap.y < albedoMap.z;
        float hi = zAboveY ? albedoMap.z : albedoMap.y, lo = zAboveY ? albedoMap.y : albedoMap.z;
        bool hiAboveX = albedoMap.x < hi;
        float peak = hiAboveX ? hi : albedoMap.x;
        float least = min(hiAboveX ? albedoMap.x : hi, lo);
        float3 tint =
            hsvToRgb(float3(mat(HSVHueShift), ((peak - least) / (peak + kFloatEpsilon)) * kGoblinTintSaturation +
                            kGoblinTintSaturationFloor, peak * 0.5));

        GoblinCrust crust = goblinCrust(i, view, baseRaw, baseXy, baseZ, sampleMap(ao, uv.ao).x);
        float3 viewNormal = mul(crust.n, view.tbn);
        return goblinJellyFinish(i, view, nvBase, viewNormal, ramp + tint, mat(Emissive) * rampAt,
                                 sampleMap(metal, uv.metal).x,
                                 crust.coat, uv.ao);
    }
};
