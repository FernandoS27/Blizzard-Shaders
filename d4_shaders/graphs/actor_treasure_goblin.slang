// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The treasure goblins drawn as cloth (`treasure_goblin_gold`, `_gemstone`, `_crafting`
// and `_resplendent`): each lays its own treasure over the albedo, then all finish as
// the monster skin does (the emissive colour, blood, the rim's override colour, the hit
// flash, wetness, the death darkening and the highlight) but for frost.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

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
    view.objectPos = i.texcoord7();
    view.uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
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
actor::Surface goblinFinish(Interpolants i, GoblinView view, float3 viewNormal, GoblinTreasure treasure, Texture2D<float4> bloodMap,
                            float2 uvEmissive, float2 uvEmissiveColor, float2 uvAo, out float wetRough, out actor::Blood blood)
{
    float flash = actor::hitFlashFresnel(viewNormal, view.geomNormal, view.viewDir);

    float emMap = actor::emissiveMap(uvEmissive, view.nDotV);
    float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? actor::boundsCylinderUv(view.objectPos)
                                                        : uvEmissiveColor;
    float emLerp = mat(EmissiveColorLerp) * treasure.mask + emMap;
    float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? sampleMap(tex11, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                     : mat(EmissiveColor).xyz;

    blood = actor::Blood(bloodMap, view.objectPos, mat(BloodinessBias), mat(BloodColor).w);
    actor::HitFlash hit = actor::HitFlash(flash, view.viewPos);
    float metalness = treasure.metal - treasure.metal * blood.cover;
    float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(view.objectPos));
    float4 over = actor::overrideColor();

    float3 color = lerp(treasure.color, emColor, emLerp);
    color = blood.albedo(color);
    color = lerp(color, over.xyz, over.w * glow);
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
    s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                     (hit.emission() + glow) +
                         ((mat(EmissiveTextureMultiplier) * (treasure.mask + emMap)) * mat(EmissiveMultiplier)) *
                             blood.emissionScale()) /
                 readExposure(tex151, exposureSampler);
    s.visible = fadeKept(i);
    s.alpha = 1.0;
    return s;
}

// The gold goblin: the base normal's share over the geometric one; the glints' parallax
// depth, least downward facing, gain and facing power; the gold (red and green, no blue)
// where the surface faces down, less the emissive mask's share of it; the roughness, less
// a quarter under blood.
static const float kGoblinGoldBaseNormal = 0.300000012;
static const float kGoblinGlintDepth = 0.00749999983;
static const float kGoblinGlintMinFacing = 0.0399999991;
static const float kGoblinGlintGain = 10.0;
static const float kGoblinGlintFacingPower = 1.29999995;
static const float2 kGoblinGold = float2(0.835528016, 0.409826010);
static const float2 kGoblinGoldMasked = float2(0.546712041, 0.306192);
static const float kGoblinGoldRoughness = 0.349999994;

/// `treasure_goblin_gold`: a gold leaf normal (tex47) bent in toward the silhouette, a
/// gold tint where the surface faces down, glints of a parallaxed noise, and the albedo's
/// brightness where the skin mask (tex145, its amount) is; no metal or roughness maps.
public struct GoblinGold : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinView view = goblinView(i);
        float2 uvAlbedo = i.texcoord12().xy;
        float rim = exp2(log2(1.0 - abs(view.nDotV)));
        float edge = powExp2(1.0 - rim, 3.0);

        // The leaf's normal over the base normal (taken toward the geometric one in
        // tangent space), then toward the geometric one again, by the edge.
        float3 leaf = mul(unpackNormal(sampleMap(tex47, uvAlbedo).xy), view.tbn);
        float3 blend = (unpackNormal(sampleMap(normal, i.texcoord14().xy).xy) - view.geomNormal) * kGoblinGoldBaseNormal +
                       view.geomNormal;
        float3 n = normalize((leaf - blend) * edge + blend);
        float3 viewNormal = mul(((n - view.geomNormal) * edge + view.geomNormal) * view.geomNormal, view.tbn);

        // Where the surface faces down, by the blended and the geometric normals.
        float down = dot(float3(0.0, -1.0, 0.0), blend);
        float downSq = down * down;
        float under = exp2(log2(1.0 - abs(dot(float3(0.0, -1.0, 0.0), view.unitGeomNormal))));
        float emMask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? view.uv0.zw : view.uv0.xy).x;
        float underMask = saturate(emMask * under);

        // Glints: a noise times itself parallaxed along the view.
        float2 uvGlint = uvAlbedo * 2.0;
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float2 uvParallax = float2(uvGlint.x - (tanView.x * kGoblinGlintDepth) * invViewLen,
                                   (tanView.y * kGoblinGlintDepth) * invViewLen + uvGlint.y);
        float facingDown = min(max(downSq, kGoblinGlintMinFacing), 1.0);
        float glint = ((sampleMap(tex46, uvGlint).x * kGoblinGlintGain) * sampleMap(tex46, uvParallax).x) *
                      powExp2(facingDown, kGoblinGlintFacingPower);

        float2 gold = (kGoblinGold - underMask * kGoblinGoldMasked) * saturate(under);
        float3 tint = sampleMap(tex11, i.texcoord14().zw).xyz;
        float3 tinted = float3((tint.x - gold.x) * downSq + gold.x, (tint.y - gold.y) * downSq + gold.y, tint.z * downSq);
        float3 hsv = rgbToHsv(tinted);
        float3 albedoMap = sampleMap(albedo, uvAlbedo).xyz;
        float peak = albedoMap.y < albedoMap.z ? albedoMap.z : albedoMap.y;
        peak = albedoMap.x < peak ? peak : albedoMap.x;
        float skin = (sampleMap(tex145, i.texcoord12().zw).x - 1.0) * mat(SkinMaskAmount) + 1.0;

        GoblinTreasure treasure;
        treasure.color = lerp(hsvToRgb(float3(hsv.x, hsv.y, (hsv.z - peak) * skin + peak)), tint, saturate(glint));
        treasure.mask = powExp2(view.objectPos.z / (actor::boundsMax().z - actor::boundsMin().z), 0.300000012) *
                        ((glint + facingDown) + (emMask * 2.0) * powExp2(rim, 4.0));
        treasure.metal = skin;
        float wetRough;
        actor::Blood blood;
        actor::Surface s = goblinFinish(i, view, viewNormal, treasure, tex159, i.texcoord13().xy, i.texcoord14().zw, i.texcoord13().zw,
                                        wetRough, blood);
        s.roughness = wetRough * (kGoblinGoldRoughness - blood.cover * 0.25);
        return s;
    }
};

/// `treasure_goblin_gemstone`: gems where a biased noise (tex98) is, each its own normal
/// (tex48), roughness (tex113) and colour (tex13, its hue turned); a bag's colour map and
/// glow toward the bottom of the bounds where the goblin is the bag.
public struct GoblinGemstone : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinView view = goblinView(i);
        float noise = sampleMap(tex98, i.texcoord14().zw).x;
        float gem = noise / ((1.0 / mat(GoblinNoiseBias) - 2.0) * (1.0 - noise) + 1.0);

        float3 n = lerp(unpackNormal(sampleMap(normal, i.texcoord15().xy).xy),
                        unpackNormal(sampleMap(tex48, i.texcoord12().zw).xy), gem);
        float3 viewNormal = mul(n, view.tbn);

        // The bag: a steep falloff from above the bounds' top to below their bottom.
        float range = actor::boundsMax().z - actor::boundsMin().z;
        float fall = saturate((view.objectPos.z - (range * 0.5 + actor::boundsMax().z)) /
                              ((actor::boundsMin().z - 1.60000002) - actor::boundsMax().z));
        float steep = powExp2(smoothCurve(fall), 10.0);
        float bag = mat(GoblinIsBag) > 0.5 ? steep / (1.0 - (1.0 - steep) * 0.888888836) : 0.0;

        float3 bagColor = sampleMap(tex11, i.texcoord16().xy).xyz;
        float3 hsv = rgbToHsv(sampleMap(tex13, i.texcoord16().zw).xyz);
        float3 gemColor = hsvToRgb(float3(hsv.x + mat(GoblinColorHueShift), hsv.y, hsv.z));
        float emMask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? view.uv0.zw : view.uv0.xy).x;

        GoblinTreasure treasure;
        treasure.color = lerp(lerp(sampleMap(albedo, i.texcoord13().xy).xyz, gemColor, gem), bagColor, bag);
        treasure.mask = emMask + (bag * 10.0) * bagColor.y;
        treasure.metal = sampleMap(metal, i.texcoord12().xy).x;
        float wetRough;
        actor::Blood blood;
        actor::Surface s = goblinFinish(i, view, viewNormal, treasure, tex159, i.texcoord15().zw, i.texcoord16().xy, i.texcoord14().xy,
                                        wetRough, blood);
        float rough = lerp(sampleMap(roughness, view.uv0.xy).x, sampleMap(tex113, i.texcoord13().zw).x, gem) * 1.5;
        s.roughness = wetRough * blood.roughness(rough);
        return s;
    }
};

// The crafting goblin: the flow's drift; the swirl's scrolls along the cylinder (v and u)
// and warp; the detail normal's drift; the green the glints shift, the
// gold its peaks are lit to, and the glow's colour.
static const float kGoblinFlowSpeed = -0.00499999989;
static const float kGoblinSwirlVSpeed = 0.0120000001;
static const float kGoblinSwirlUSpeed = 0.0500000007;
static const float kGoblinSwirlWarp = 0.699999988;
static const float kGoblinDetailSpeed = 0.00999999978;
static const float3 kGoblinCraftGreen = float3(0.039947, 0.108711, 0.000367);
static const float3 kGoblinCraftGlintShift = float3(-0.038745, -0.100338, 0.00012600003);
static const float2 kGoblinCraftPeakGold = float2(0.24450499, 0.47083598);
static const float3 kGoblinCraftGlow = float3(0.715466, 1.0, 0.031551);

/// `treasure_goblin_crafting`: crafting stuff swirling around the cylinder (tex159, read
/// three times along a flow, tex88), its own detail normal (tex52) over the base one, a
/// green over the albedo by overlay, lit gold on the swirl's peaks; the blood map is tex160.
public struct GoblinCrafting : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinView view = goblinView(i);
        float2 cyl = heroCylinderUv(view.objectPos.xyz);
        float folded = seamlessTurns(cyl.x);
        float2 grad = float2(folded, cyl.y);
        float2 gradX = ddxCoarse(grad), gradY = ddyCoarse(grad);

        float time = scene::time(), scroll = actor::frostScroll();
        float2 flow = sampleMap(tex88, float2(time * kGoblinFlowSpeed + i.texcoord11().z * 0.300000012,
                                             time * kGoblinFlowSpeed + i.texcoord11().w * 0.300000012)).xy;
        float warp = tex159.SampleGrad(d4Sampler0, cyl * 2.0, gradX, gradY).x * kGoblinSwirlWarp;
        float vScroll = (cyl.y + time * kGoblinSwirlVSpeed) + scroll;
        float uScroll = (cyl.x + time * kGoblinSwirlUSpeed) + scroll;
        float2 distort = float2((i.texcoord11().z - 0.5) + flow.x, (i.texcoord11().w - 0.5) + flow.y);
        float2 uvSwirl = float2((((uScroll * 4.0) + i.texcoord10().x * 0.5) + distort.x) + warp,
                                (((vScroll * 10.0) + i.texcoord10().y * 0.5) + distort.y) + warp);
        float swirl = tex159.SampleGrad(d4Sampler0, uvSwirl, gradX, gradY).x;
        float2 uvDetail = float2(((time * kGoblinDetailSpeed + cyl.x) + scroll) + warp,
                                 ((time * kGoblinDetailSpeed + cyl.y) + scroll) + warp);

        // The detail normal over the base one (whiteout), taken in by the swirl.
        float3 baseN = unpackNormal(sampleMap(normal, i.texcoord13().xy).xy);
        float4 detailMap = sampleMap(tex52, uvDetail);
        float2 detailXy = detailMap.xy * 2.0 - 1.0;
        // The detail normal at five times its strength (x and y unpacked to -5..5).
        float3 detailN = float3(detailMap.x * 10.0 - 5.0, detailMap.y * 10.0 - 5.0, (normalZ(detailXy) - 1.0) * 5.0 + 1.0);
        float3 whiteout = normalize(float3(detailN.z * baseN.x + detailN.x * baseN.z, detailN.z * baseN.y + detailN.y * baseN.z,
                                           detailN.z * baseN.z));
        float3 viewNormal = mul((whiteout - baseN) * clamp(swirl * 2.0 + 1.0, 0.0, 1.0) + baseN, view.tbn);
        float3 nvBase = mul(baseN, view.tbn);
        float3 leant = (nvBase - view.geomNormal) * 0.400000006 + view.geomNormal;
        float shade = powExp2(1.0 - abs(dot(view.viewVec, normalize(leant))), 0.400000006);
        float invShade = 1.0 - shade;

        float sparkle = tex159.SampleGrad(d4Sampler0, float2(((vScroll * 5.0) + uScroll) + distort.x, distort.y + vScroll * 10.0),
                                          gradX, gradY).x;
        float glints = saturate(powExp2(sparkle, 0.300000012) * exp2(log2(invShade)));
        float peaks = clamp(powExp2(swirl, 3.5), 0.0, 1.0);
        float3 glintShift = glints * kGoblinCraftGlintShift;
        float3 green = glintShift + kGoblinCraftGreen;
        float3 lit = float3(peaks * (kGoblinCraftPeakGold.x - glintShift.x) + green.x,
                            peaks * (kGoblinCraftPeakGold.y - glintShift.y) + green.y, green.z - peaks * green.z);

        float3 albedoMap = sampleMap(albedo, i.texcoord11().zw).xyz;
        float3 overlay;
        overlay.x = lit.x > 0.5 ? 1.0 - ((1.0 - lit.x) * 2.0) * (1.0 - albedoMap.x) : (lit.x * 2.0) * albedoMap.x;
        overlay.y = lit.y > 0.5 ? 1.0 - ((1.0 - lit.y) * 2.0) * (1.0 - albedoMap.y) : (lit.y * 2.0) * albedoMap.y;
        overlay.z = lit.z > 0.5 ? 1.0 - ((1.0 - lit.z) * 2.0) * (1.0 - albedoMap.z) : (lit.z * 2.0) * albedoMap.z;

        float glow = saturate(swirl * 2.0) * clamp(powExp2(invShade, 0.300000012), 0.100000001, 1.0);
        float rim = shade * (swirl * 2.0);
        float3 plain = ((lit - overlay) + glow * (kGoblinCraftGlow - lit)) * glints + overlay;
        float3 dyed = saturate(rim) * (albedoMap * green - overlay) + overlay;
        float3 based = clamp(rim * rim, 0.0, 0.200000003) * (lit - dyed) + dyed;

        GoblinTreasure treasure;
        treasure.color = mat(UseBaseGoblinColor) > 0.5 ? based : plain;
        treasure.mask = glow * shade;
        treasure.metal = sampleMap(metal, i.texcoord11().xy).x;
        float wetRough;
        actor::Blood blood;
        actor::Surface s = goblinFinish(i, view, viewNormal, treasure, tex160, i.texcoord12().xy, i.texcoord13().zw, i.texcoord12().zw,
                                        wetRough, blood);
        s.roughness = wetRough * blood.roughness(sampleMap(roughness, view.uv0.xy).x);
        return s;
    }
};

// The resplendent goblin's CBMatTex rows: its detail normals', its noise's, its bumps' and
// its gradient's (the translator's, as read).
#ifndef D4_MATTEX_GOBLIN_DETAIL
#define D4_MATTEX_GOBLIN_DETAIL 0
#endif
#ifndef D4_MATTEX_GRADIENT_NOISE
#define D4_MATTEX_GRADIENT_NOISE 0
#endif
#ifndef D4_MATTEX_BUMP
#define D4_MATTEX_BUMP 0
#endif
#ifndef D4_MATTEX_GRADIENT
#define D4_MATTEX_GRADIENT 0
#endif

// The resplendent goblin's sky, from the top of the bounds to their bottom, each colour
// faded by the base normal's fresnel; and its fixed light, (1, 0, 3) normalised in the
// object's frame.
static const float3 kGoblinSkyTop = float3(0.476177, 0.042987, 0.84337);
static const float3 kGoblinSkyTopFade = float3(0.439148, 0.039684, 0.75185204);
static const float3 kGoblinSkyBottom = float3(0.965815, 0.329729, 1.0);
static const float3 kGoblinSkyBottomFade = float3(0.726987, 0.31366098, 0.55767703);
static const float3 kGoblinLight = float3(0.31622776, 0.0, 0.94868326);

/// `treasure_goblin_resplendent`: the parallax iridescence's pieces (a distorted alpha
/// noise, two bump-offset reads of a pattern, a gradient ramp by a noisy fresnel) as a
/// jewelled layer on the albedo, under a sky by height and a fixed light, over a gradient
/// (tex90) read by a sheen; two parallaxed detail normals (tex48 drifting, tex49) on the
/// base one.
public struct GoblinResplendent : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinView view = goblinView(i);
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));

        // Two detail normals read along the view, the first drifting unless the base colour is used.
        float2 drift = float2(scene::time() * -0.1, scene::time() * -0.05);
        float2 uvDetail1 = matTexTransform(D4_MATTEX_GOBLIN_DETAIL,
                                             float2(view.uv0.x - (tanView.x * 0.075) * invViewLen,
                                                    (tanView.y * 0.075) * invViewLen + view.uv0.y));
        float2 uvDetail2 = matTexTransform(D4_MATTEX_GOBLIN_DETAIL,
                                             float2(view.uv0.x - (tanView.x * 0.22500001) * invViewLen,
                                                    (tanView.y * 0.22500001) * invViewLen + view.uv0.y));
        float4 detailMap1 = sampleMap(tex48, float2((drift.x - mat(UseBaseGoblinColor) * drift.x) + uvDetail1.x * 5.0,
                                                   (drift.y - mat(UseBaseGoblinColor) * drift.y) + uvDetail1.y * 5.0));
        float4 detailMap2 = sampleMap(tex49, uvDetail2);
        float2 detail1 = detailMap1.xy * 2.0 - 1.0, detail2 = detailMap2.xy * 2.0 - 1.0;
        float detailZ1 = normalZ(detail1);
        float detailZ2 = normalZ(detail2);
        float3 nvBase = mul(unpackNormal(sampleMap(normal, i.texcoord14().xy).xy), view.tbn);
        float3 base = (nvBase - view.geomNormal) * 0.5 + view.geomNormal;
        float3 n = normalize(float3((base.x - 2.4) + (detailMap2.x + detailMap1.x) * 2.4,
                                    (base.y - 2.4) + (detailMap2.y + detailMap1.y) * 2.4,
                                    (base.z + 2.0) + ((detailZ1 - 2.0) + detailZ2) * 1.2));
        float3 viewNormal = mul(n, view.tbn);

        // The jewels: the parallax iridescence's distortion, alpha noise and bumps.
        float2 distortXy = sampleMapWith(tex105, uvNoiseSampler, i.texcoord14().zw).xy * 2.0 - 1.0;
        float2 lean = float2(((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength)) * actor::uvClock() +
                                 viewNormal.x * 3.0,
                             ((mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength)) * actor::uvClock() +
                                 viewNormal.y * 3.0);
        float facing = (exp2(log2(1.0 - view.nDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
        float bump = mat(BumpHeight) - 0.5;
        float offset2 = bump * (mat(Noise2BumpOffset) * facing), offset1 = bump * (mat(Noise1BumpOffset) * facing);
        float2 uvNoise2 = float2((mat(UVDistortionNoise2Strength) * lean.x + i.texcoord13().z) +
                                     (offset2 * tanView.x) * invViewLen,
                                 (mat(UVDistortionNoise2Strength) * lean.y + i.texcoord13().w) -
                                     (offset2 * tanView.y) * invViewLen);
        float2 uvNoise1 = float2((mat(UVDistortionNoise1Strength) * lean.x + i.texcoord12().x) +
                                     (offset1 * tanView.x) * invViewLen,
                                 (mat(UVDistortionNoise1Strength) * lean.y + i.texcoord12().y) -
                                     (offset1 * tanView.y) * invViewLen);
        float alphaNoise = saturate((sampleMapWith(tex98, uvNoiseSampler, uvNoise2).x * mat(AlphaNoiseMultiplier)) *
                                    sampleMapWith(tex97, uvNoiseSampler, uvNoise1).x);
        bool cylinder = mat(CustomGradientIridescentUVType) == MapUv.BoundsCylinder;
        float2 uvPattern = cylinder ? heroCylinderUv(view.objectPos.xyz) : view.uv0.xy;
        float2 uvGradient = cylinder ? actor::boundsCylinderUv(view.objectPos) : view.uv0.xy;
        float2 uvBump = matTexTransform(D4_MATTEX_BUMP, uvPattern);
        float3 leant = (view.geomNormal - viewNormal) * mat(FresnelVertexNormalInfluence) + viewNormal;
        float leanFresnel = powExp2(1.0 - dot(view.viewVec, normalize(leant)), mat(IridescentFresnelPower));
        float offsetA = leanFresnel * (mat(BumpHeight) - 0.25), offsetB = leanFresnel * bump;
        float bumpA = sampleMap(tex202, float2((uvBump.x + 0.25) + (offsetA * tanView.x) * invViewLen,
                                              (uvBump.y + 0.25) - (offsetA * tanView.y) * invViewLen)).x;
        float bumpB = sampleMap(tex202, float2((offsetB * tanView.x) * invViewLen + uvBump.x,
                                              uvBump.y - (offsetB * tanView.y) * invViewLen)).x;
        float3 albedoMap = sampleMap(albedo, i.texcoord11().zw).xyz;
        float peakYz = albedoMap.y < albedoMap.z ? albedoMap.z : albedoMap.y;
        float peak = exp2(log2(albedoMap.x < peakYz ? peakYz : albedoMap.x));
        float layer = max(alphaNoise * 0.5, peak + (bumpB + bumpA) * 2.0);

        // The gradient ramp by the final normal's fresnel and a noise, over the tinted albedo.
        float3 unitViewNormal = normalize(viewNormal);
        float nvDotV = dot(view.viewVec, unitViewNormal);
        float noise = sampleMap(tex98, matTexTransform(D4_MATTEX_GRADIENT_NOISE, uvPattern)).x * mat(GradientNoiseStrength);
        float shift = mat(GradientShiftStrength) * (powExp2(1.0 - nvDotV, mat(IridescentFresnelPower)) + noise);
        float grad = sampleMap(tex107, matTexTransform(D4_MATTEX_GRADIENT, uvGradient)).x;
        float3 ramp = sampleMap(tex89, float2(shift, shift)).xyz;
        float rampYz = ramp.y < ramp.z ? ramp.z : ramp.y;
        float weight = powExp2(grad, 0.25) * (ramp.x < rampYz ? rampYz : ramp.x);
        float3 tinted = (mat(Emissive2ColorMultiplier) * layer) * albedoMap;
        float3 jewel = weight * (ramp - tinted) + tinted;

        // A sky by height and the base normal's facing, where the fresnel is; then the metal.
        float height = 1.0 - view.objectPos.z / (actor::boundsMax().z - actor::boundsMin().z);
        float skyFresnel = exp2(log2(1.0 - abs(dot(view.viewVec, normalize(base)))));
        float3 top = kGoblinSkyTop - skyFresnel * kGoblinSkyTopFade;
        float3 bottom = kGoblinSkyBottom - skyFresnel * kGoblinSkyBottomFade;
        float3 sky = (top - bottom) * height + bottom;
        float fresnel = actor::fresnel(nvDotV, mat(FresnelDoubleSided), 0.5, 1.2);
        float3 shaded = (sky * jewel - jewel) * fresnel + jewel;
        float metalMap = sampleMap(metal, i.texcoord11().xy).x;
        float3 metalMix = metalMap * (albedoMap - shaded) + shaded;

        // A fixed light, (1, 0, 3) of the object's frame, in view space; the gradient by a sheen.
        float3x4 worldMat = draw::world();
        float3 lightWorld = float3(mad(worldMat[0].z, kGoblinLight.z, worldMat[0].x * kGoblinLight.x),
                                   mad(worldMat[1].z, kGoblinLight.z, worldMat[1].x * kGoblinLight.x),
                                   mad(worldMat[2].z, kGoblinLight.z, worldMat[2].x * kGoblinLight.x));
        float4x4 viewMat = scene::view();
        float3 light = float3(mad(viewMat[0].z, lightWorld.z, mad(viewMat[0].y, lightWorld.y, viewMat[0].x * lightWorld.x)),
                              mad(viewMat[1].z, lightWorld.z, mad(viewMat[1].y, lightWorld.y, viewMat[1].x * lightWorld.x)),
                              mad(viewMat[2].z, lightWorld.z, mad(viewMat[2].y, lightWorld.y, viewMat[2].x * lightWorld.x)));
        float nDotL = dot(light, view.geomNormal);
        float3 halfway = normalize((view.viewDir - light) * 0.5 + light);
        float3 sheenN = normalize(normalize(float3((base.x - 0.6) + detailMap1.x * 1.2, (base.y - 0.6) + detailMap1.y * 1.2,
                                                   (base.z + 0.5) + (detailZ1 - 1.0) * 0.6)));
        float sheen = exp2(log2(1.0 - dot(halfway, sheenN)));
        float gradU = (sheen + sampleMap(tex98, matTexTransform(D4_MATTEX_GRADIENT_NOISE, uvGradient)).x) * 0.6;
        float3 gradient = sampleMap(tex90, float2(gradU, gradU)).xyz;
        float upper = saturate(powExp2((1.0 - fresnel) + height * 0.3, 3.0) * 0.2);
        float lit = max(upper, powExp2(nDotL, 0.9) * fresnel);
        float glow = clamp(saturate(upper * powExp2(nDotL, 0.4)), 0.0, 1.0);

        GoblinTreasure treasure;
        treasure.color = saturate(lit) * (metalMix - gradient) + gradient;
        treasure.mask = lerp(glow * 19.9 + 0.1, glow * 7.9 + 0.1, mat(UseBaseGoblinColor));
        treasure.metal = metalMap;
        float wetRough;
        actor::Blood blood;
        actor::Surface s = goblinFinish(i, view, viewNormal, treasure, tex159, i.texcoord15().xy, i.texcoord16().zw, i.texcoord13().xy,
                                        wetRough, blood);
        s.roughness = wetRough * blood.roughness(sampleMap(roughness, view.uv0.xy).x);
        return s;
    }
};

// The jelly goblins' CBMatTex rows: the distortion's and the two noises' (the translator's,
// as read).
#ifndef D4_MATTEX_GOBLIN_DISTORTION
#define D4_MATTEX_GOBLIN_DISTORTION 0
#endif
#ifndef D4_MATTEX_GOBLIN_NOISE1
#define D4_MATTEX_GOBLIN_NOISE1 0
#endif
#ifndef D4_MATTEX_GOBLIN_NOISE2
#define D4_MATTEX_GOBLIN_NOISE2 0
#endif

/// The jelly goblins' translucency: the hero colour by its intensity (at least the
/// minimum brightness) and a mask (tex86); always on.
float3 goblinJellyTranslucency(float2 uvMask)
{
    float amount = saturate(max(mat(TranslucencyIntensity), mat(TranslucencyMinimumBrightness))) *
                   (sampleMap(tex86, uvMask).x * 0.75 + 0.25);
    return mat(TranslucencyColorHero).xyz * amount;
}

public struct GoblinObolTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i) { return goblinJellyTranslucency(i.texcoord13().zw); }
};

/// The jelly goblins' finish: blood on the colour, the hit flash, the vertex colour,
/// wetness, a grey coat, darker once dead, the highlight, then the override colour on the
/// rim; @p flashNormal is the normal the hit flash's fresnel takes, @p emission the emission before
/// blood dims it. The coat roughens and unmetals too; no dither, the alpha 0.95.
actor::Surface goblinJellyFinish(Interpolants i, GoblinView view, float3 flashNormal, float3 viewNormal, float3 color, float emission,
                                 float metalMap, actor::Frost coat, float2 uvAo)
{
    float flash = actor::hitFlashFresnel(flashNormal, view.geomNormal, view.viewDir);

    actor::Blood blood = actor::Blood(tex159, view.objectPos, mat(BloodinessBias), mat(BloodColor).w);
    actor::HitFlash hit = actor::HitFlash(flash, view.viewPos);
    float metalness = metalMap - metalMap * blood.cover;
    float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(view.objectPos));
    float4 over = actor::overrideColor();

    color = blood.albedo(color);
    actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
    color = hit.over(color);
    color = mat(UseVertexColor) > 0.5 ? color * ((i.color0().xyz - 1.0) * mat(VertexColorInfluence) + 1.0) : color;
    color = coat.albedo(color * wet.darkening(metalness));
    float3 highlight = actor::highlight(view.nDotV);
    float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());

    actor::Surface s;
    s.albedo = lerp(actor::darkenAndHighlight(color, death, highlight), over.xyz, over.w * glow);
    float wetRough = wet.smoothing(metalness);
    s.roughness = coat.roughness(blood.roughness(sampleMap(roughness, view.uv0.xy).x) * wetRough);
    s.metal = coat.metal(metalness);
    s.ao = sampleMap(ao, uvAo).x * mat(AOMultiplier);
    s.viewNormal = viewNormal;
    s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                     emission * blood.emissionScale() + hit.emission()) /
                     readExposure(tex151, exposureSampler) + glow;
    s.visible = true;
    s.alpha = 0.949999988;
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

GoblinCrust goblinCrust(Interpolants i, GoblinView view, float2 baseRaw, float2 baseXy, float baseZ, float ao)
{
    float vertexMask = i.texcoord10().z;
    float edge = powExp2(saturate((saturate(vertexMask) - 0.349999994) * 2.0), 5.0);
    float cavity = saturate(1.0 - powExp2(ao, 15.0));
    float low = saturate((vertexMask - 0.100000001) * 2.0);
    float speck = low * sampleMap(tex46, view.objectPos.xy * 1.25).x;
    float crust = sampleMap(tex46, view.objectPos.xy * 2.5).x * saturate(cavity * edge + edge) + (low * 0.699999988) * (speck * speck);
    float top = saturate(powExp2(actor::boundsAt(view.objectPos, 2) * 1.25, 10.0));
    float scroll = actor::frostScroll();
    float flake = sampleMap(tex46, float2(mad(view.uv0.x, 2.0, scroll), mad(view.uv0.y, 2.0, scroll))).x;

    GoblinCrust o;
    o.coat = actor::Frost(actor::surfaceState().y * saturate((flake * crust) * top));
    o.n = o.coat.normalFromRaw(baseRaw, baseXy, baseZ, view.objectPos);
    return o;
}

/// `treasure_goblin_obol`: a ramp (tex89) read by two distorted, bump-offset noises (tex100,
/// tex99) and a fresnel, as albedo and emissive mask, under the crust; translucent.
public struct GoblinObol : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinView view = goblinView(i);
        float2 cyl = actor::boundsCylinderUv(view.objectPos);
        bool own = mat(FlowGemUVMethod) == GemUv.UvSets;
        float2 distortXy = sampleMapWith(tex105, uvNoiseSampler,
                                        matTexTransform(D4_MATTEX_GOBLIN_DISTORTION,
                                                          own ? i.texcoord14().zw : cyl)).xy * 2.0 - 1.0;
        float2 lean = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                             (mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength));
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float offset1 = bump * mat(Noise1BumpOffset), offset2 = mat(Noise2BumpOffset) * bump;
        float2 uv1 = own ? i.texcoord13().xy : cyl;
        float4 row0 = gMatTex[D4_MATTEX_GOBLIN_NOISE1], row1 = gMatTex[D4_MATTEX_GOBLIN_NOISE1 + 1];
        float2 uvNoise1 = float2(((row0.w + mat(UVDistortionNoise4Strength) * lean.x) + mad(row0.y, uv1.y, row0.x * uv1.x)) +
                                     (offset1 * tanView.x) * invViewLen,
                                 ((row1.w + mat(UVDistortionNoise4Strength) * lean.y) + mad(row1.y, uv1.y, row1.x * uv1.x)) -
                                     (offset1 * tanView.y) * invViewLen);
        float2 uv2 = matTexTransform(D4_MATTEX_GOBLIN_NOISE2, own ? i.texcoord12().xy : cyl);
        float2 uvNoise2 = float2((uv2.x + mat(UVDistortionNoise3Strength) * lean.x) + (offset2 * tanView.x) * invViewLen,
                                 (uv2.y + mat(UVDistortionNoise3Strength) * lean.y) - (offset2 * tanView.y) * invViewLen);
        float noise = saturate(mat(AlphaNoiseMultiplier) * (sampleMapWith(tex99, uvNoiseSampler, uvNoise2).x +
                                                             sampleMapWith(tex100, uvNoiseSampler, uvNoise1).x));
        float fresColor = saturate(saturate(powExp2(1.0 - view.nDotV, mat(FresnelPowerColor)) * mat(FresnelSlopeColor)) +
                                   mat(FresnelBias));
        float rampAt = noise + fresColor;
        float3 ramp = sampleMapWith(tex89, rampSampler, float2(rampAt, rampAt)).xyz;

        float4 normalMap = sampleMap(normal, i.texcoord12().zw);
        float2 baseRaw = normalMap.xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 nvBase = mul(float3(baseXy, baseZ), view.tbn);
        GoblinCrust crust = goblinCrust(i, view, baseRaw, baseXy, baseZ, sampleMap(ao, i.texcoord11().zw).x);
        float3 viewNormal = mul(crust.n, view.tbn);

        // The emissive map by its fresnel, and the emissive colour.
        float mask = mat(Emissive) * saturate(rampAt);
        float emMap = actor::emissiveMap(i.texcoord14().xy, view.nDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? cyl : i.texcoord15().xy;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? sampleMap(tex11, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        return goblinJellyFinish(i, view, nvBase, viewNormal, lerp(ramp, emColor, mat(EmissiveColorLerp) * mask + emMap),
                                 (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier),
                                 sampleMap(metal, i.texcoord11().xy).x, crust.coat, i.texcoord11().zw);
    }
};

public struct GoblinGelatinousTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i) { return goblinJellyTranslucency(i.texcoord14().xy); }
};

/// `treasure_goblin_gelatinous`: a ramp (tex89) read by two distorted, bump-offset noises
/// (tex100, tex99) off the fresnel and a fresnel of the normal, plus the albedo's colour
/// turned to a hue, under the crust; the ramp's place is the emissive mask; translucent.
public struct GoblinGelatinous : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        GoblinView view = goblinView(i);
        float2 cyl = actor::boundsCylinderUv(view.objectPos);
        bool own = mat(FlowGemUVMethod) == GemUv.UvSets;
        float2 distortXy = sampleMapWith(tex105, uvNoiseSampler,
                                        matTexTransform(D4_MATTEX_GOBLIN_DISTORTION,
                                                          own ? i.texcoord14().zw : cyl)).xy * 2.0 - 1.0;
        float2 lean = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                             (mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength));
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float offset1 = bump * mat(Noise1BumpOffset), offset2 = mat(Noise2BumpOffset) * bump;
        float2 uv1 = own ? i.texcoord13().zw : cyl, uv2 = own ? i.texcoord12().zw : cyl;
        float2 uvNoise1 = float2((uv1.x + mat(UVDistortionNoise4Strength) * lean.x) + (offset1 * tanView.x) * invViewLen,
                                 (uv1.y + mat(UVDistortionNoise4Strength) * lean.y) - (offset1 * tanView.y) * invViewLen);
        float2 uvNoise2 = float2((uv2.x + mat(UVDistortionNoise3Strength) * lean.x) + (offset2 * tanView.x) * invViewLen,
                                 (uv2.y + mat(UVDistortionNoise3Strength) * lean.y) - (offset2 * tanView.y) * invViewLen);
        float noise = saturate(mat(AlphaNoiseMultiplier) * (sampleMapWith(tex99, uvNoiseSampler, uvNoise2).x +
                                                             sampleMapWith(tex100, uvNoiseSampler, uvNoise1).x));
        float fresColor = saturate(powExp2(1.0 - view.nDotV, mat(FresnelPowerColor)) * mat(FresnelSlopeColor));

        float4 normalMap = sampleMap(normal, i.texcoord13().xy);
        float2 baseRaw = normalMap.xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 nvBase = mul(float3(baseXy, baseZ), view.tbn);
        float3 leant = (view.geomNormal - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = actor::fresnel(dot(view.viewVec, normalize(leant)), mat(FresnelDoubleSided), mat(FresnelPower),
                                       mat(FresnelSlope));
        float rampAt = saturate((noise - noise * fresColor) * 1.25) + fresnel;
        float3 ramp = sampleMapWith(tex89, rampSampler, float2(rampAt, rampAt)).xyz;

        // The albedo's saturation and peak, at the material's hue.
        float3 albedoMap = sampleMap(albedo, i.texcoord11().zw).xyz;
        bool zAboveY = albedoMap.y < albedoMap.z;
        float hi = zAboveY ? albedoMap.z : albedoMap.y, lo = zAboveY ? albedoMap.y : albedoMap.z;
        bool hiAboveX = albedoMap.x < hi;
        float peak = hiAboveX ? hi : albedoMap.x;
        float least = min(hiAboveX ? albedoMap.x : hi, lo);
        float3 tint = hsvToRgb(float3(mat(HSVHueShift), ((peak - least) / (peak + kFloatEpsilon)) * 0.050000012 + 0.75, peak * 0.5));

        GoblinCrust crust = goblinCrust(i, view, baseRaw, baseXy, baseZ, sampleMap(ao, i.texcoord12().xy).x);
        float3 viewNormal = mul(crust.n, view.tbn);
        return goblinJellyFinish(i, view, nvBase, viewNormal, ramp + tint, mat(Emissive) * rampAt, sampleMap(metal, i.texcoord11().xy).x,
                                 crust.coat, i.texcoord12().xy);
    }
};
