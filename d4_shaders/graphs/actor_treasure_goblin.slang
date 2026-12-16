// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The treasure goblins drawn as cloth (`treasure_goblin_gold`, `_gemstone`, `_crafting`
// and `_resplendent`): each lays its own treasure over the albedo, then all finish as
// the monster skin does (the emissive colour, blood, the rim's override colour, the hit
// flash, wetness, the death darkening and the highlight) but for frost.

implementing d4_shaders;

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
    float3 p, g, v0, vd, v, gn, c, bitangent;
    float4 t, obj, uv0;
    float3x3 tbn;
    float nDotV;
};

GoblinView goblinView(D4Interpolants i)
{
    GoblinView view;
    view.p = i.viewPosition();
    view.g = i.viewNormal();
    view.t = i.viewTangent();
    view.obj = i.texcoord7();
    view.uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
    view.v0 = -view.p;
    view.vd = normalize(view.v0);
    view.v = normalize(view.vd);
    view.gn = normalize(view.g);
    view.nDotV = dot(view.v, view.gn);
    view.c = cross(view.g, view.t.xyz);
    view.bitangent = view.c * view.t.w;
    view.tbn = float3x3(view.t.xyz, view.bitangent, view.g);
    return view;
}

/// The view vector in the tangent frame, the bitangent's x term reassociated as the game's.
float3 goblinTangentView(GoblinView view)
{
    return float3(mad(view.t.z, view.v0.z, mad(view.t.y, view.v0.y, view.t.x * view.v0.x)),
                  mad(view.bitangent.z, view.v0.z, mad(view.bitangent.y, view.v0.y, (view.t.w * view.v0.x) * view.c.x)),
                  mad(view.g.z, view.v0.z, mad(view.g.y, view.v0.y, view.g.x * view.v0.x)));
}

/// The finish: the treasure toward the emissive colour, blood, the override colour on
/// the rim, the hit flash and wetness, darker once dead, and the highlight. The roughness
/// is the caller's, times @p wetRough; @p blood is the blood's amount.
D4ActorSurface goblinFinish(D4Interpolants i, GoblinView view, float3 viewNormal, GoblinTreasure treasure, Texture2D<float4> bloodMap,
                            float2 uvEmissive, float2 uvEmissiveColor, float2 uvAo, out float wetRough, out float blood)
{
    float flash = d4HitFlashFresnel(viewNormal, view.g, view.vd);

    float emMap = d4ActorEmissiveMap(uvEmissive, view.nDotV);
    float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(view.obj), 1.0 - d4BoundsAt(view.obj, 2))
                                                        : uvEmissiveColor;
    float emLerp = mat(EmissiveColorLerp) * treasure.mask + emMap;
    float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                     : mat(EmissiveColor).xyz;

    blood = d4ActorBlood(bloodMap, view.obj, mat(BloodinessBias), mat(BloodColor).w);
    D4ActorHitFlash hit = D4ActorHitFlash(flash, view.p);
    float metalness = treasure.metal - treasure.metal * blood;
    float glow = d4ActorRimGlow(normalize(viewNormal), d4BoundsHeight(view.obj));
    float4 over = d4ActorOverrideColor();

    float3 color = lerp(treasure.color, emColor, emLerp);
    color = lerp(color, mat(BloodColor).xyz, blood);
    color = lerp(color, over.xyz, over.w * glow);
    float wet = d4ActorWetness();
    color = hit.over(color) * d4WetDarkenMonster(metalness, wet);
    float3 highlight = d4ActorHighlight(view.nDotV);
    float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

    D4ActorSurface s;
    s.albedo = d4DarkenAndHighlight(color, death, highlight);
    wetRough = d4WetRoughnessMonster(metalness, wet);
    s.roughness = 0.0;
    s.metal = d4BoostedMetal(metalness);
    s.ao = d4Sample(ao, uvAo).x * mat(AOMultiplier);
    s.viewNormal = viewNormal;
    s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                     (hit.emission() + glow) +
                         ((mat(EmissiveTextureMultiplier) * (treasure.mask + emMap)) * mat(EmissiveMultiplier)) *
                             d4BloodEmissionScale(blood)) /
                 d4Exposure(tex151, exposureSampler);
    s.visible = d4FadeKept(i);
    s.alpha = 1.0;
    return s;
}

/// `treasure_goblin_gold`: a gold leaf normal (tex47) bent in toward the silhouette, a
/// gold tint where the surface faces down, glints of a parallaxed noise, and the albedo's
/// brightness where the skin mask (tex145, its amount) is; no metal or roughness maps.
public struct GoblinGold : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        GoblinView view = goblinView(i);
        float2 uvAlbedo = i.texcoord12().xy;
        float rim = exp2(log2(1.0 - abs(view.nDotV)));
        float edge = d4Pow(1.0 - rim, 3.0);

        // The leaf's normal over the base normal (taken toward the geometric one in
        // tangent space), then toward the geometric one again, by the edge.
        float3 leaf = mul(d4UnpackNormal(d4Sample(tex47, uvAlbedo).xy), view.tbn);
        float3 blend = (d4UnpackNormal(d4Sample(normal, i.texcoord14().xy).xy) - view.g) * 0.300000012 + view.g;
        float3 n = normalize((leaf - blend) * edge + blend);
        float3 nv = mul(((n - view.g) * edge + view.g) * view.g, view.tbn);

        // Where the surface faces down, by the blended and the geometric normals.
        float down = dot(float3(0.0, -1.0, 0.0), blend);
        float downSq = down * down;
        float under = exp2(log2(1.0 - abs(dot(float3(0.0, -1.0, 0.0), view.gn))));
        float emMask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? view.uv0.zw : view.uv0.xy).x;
        float underMask = saturate(emMask * under);

        // Glints: a noise times itself parallaxed along the view.
        float2 uvGlint = uvAlbedo * 2.0;
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));
        float2 uvParallax = float2(uvGlint.x - (tanView.x * 0.00749999983) * invViewLen,
                                   (tanView.y * 0.00749999983) * invViewLen + uvGlint.y);
        float facingDown = min(max(downSq, 0.0399999991), 1.0);
        float glint = ((d4Sample(tex46, uvGlint).x * 10.0) * d4Sample(tex46, uvParallax).x) * d4Pow(facingDown, 1.29999995);

        float2 gold = float2(0.835528016 - underMask * 0.546712041, 0.409826010 - underMask * 0.306192) * saturate(under);
        float3 tint = d4Sample(tex11, i.texcoord14().zw).xyz;
        float3 tinted = float3((tint.x - gold.x) * downSq + gold.x, (tint.y - gold.y) * downSq + gold.y, tint.z * downSq);
        float3 hsv = d4RgbToHsv(tinted);
        float3 albedoMap = d4Sample(albedo, uvAlbedo).xyz;
        float peak = albedoMap.y < albedoMap.z ? albedoMap.z : albedoMap.y;
        peak = albedoMap.x < peak ? peak : albedoMap.x;
        float skin = (d4Sample(tex145, i.texcoord12().zw).x - 1.0) * mat(SkinMaskAmount) + 1.0;

        GoblinTreasure treasure;
        treasure.color = lerp(d4HsvToRgb(float3(hsv.x, hsv.y, (hsv.z - peak) * skin + peak)), tint, saturate(glint));
        treasure.mask = d4Pow(view.obj.z / (d4BoundsMax().z - d4BoundsMin().z), 0.300000012) *
                        ((glint + facingDown) + (emMask * 2.0) * d4Pow(rim, 4.0));
        treasure.metal = skin;
        float wetRough, blood;
        D4ActorSurface s = goblinFinish(i, view, nv, treasure, tex159, i.texcoord13().xy, i.texcoord14().zw, i.texcoord13().zw,
                                        wetRough, blood);
        s.roughness = wetRough * (0.349999994 - blood * 0.25);
        return s;
    }
};

/// `treasure_goblin_gemstone`: gems where a biased noise (tex98) is, each its own normal
/// (tex48), roughness (tex113) and colour (tex13, its hue turned); a bag's colour map and
/// glow toward the bottom of the bounds where the goblin is the bag.
public struct GoblinGemstone : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        GoblinView view = goblinView(i);
        float noise = d4Sample(tex98, i.texcoord14().zw).x;
        float gem = noise / ((1.0 / mat(GoblinNoiseBias) - 2.0) * (1.0 - noise) + 1.0);

        float3 n = lerp(d4UnpackNormal(d4Sample(normal, i.texcoord15().xy).xy),
                        d4UnpackNormal(d4Sample(tex48, i.texcoord12().zw).xy), gem);
        float3 nv = mul(n, view.tbn);

        // The bag: a steep falloff from above the bounds' top to below their bottom.
        float range = d4BoundsMax().z - d4BoundsMin().z;
        float fall = saturate((view.obj.z - (range * 0.5 + d4BoundsMax().z)) /
                              ((d4BoundsMin().z - 1.60000002) - d4BoundsMax().z));
        float steep = d4Pow(d4SmoothCurve(fall), 10.0);
        float bag = mat(GoblinIsBag) > 0.5 ? steep / (1.0 - (1.0 - steep) * 0.888888836) : 0.0;

        float3 bagColor = d4Sample(tex11, i.texcoord16().xy).xyz;
        float3 hsv = d4RgbToHsv(d4Sample(tex13, i.texcoord16().zw).xyz);
        float3 gemColor = d4HsvToRgb(float3(hsv.x + mat(GoblinColorHueShift), hsv.y, hsv.z));
        float emMask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? view.uv0.zw : view.uv0.xy).x;

        GoblinTreasure treasure;
        treasure.color = lerp(lerp(d4Sample(albedo, i.texcoord13().xy).xyz, gemColor, gem), bagColor, bag);
        treasure.mask = emMask + (bag * 10.0) * bagColor.y;
        treasure.metal = d4Sample(metal, i.texcoord12().xy).x;
        float wetRough, blood;
        D4ActorSurface s = goblinFinish(i, view, nv, treasure, tex159, i.texcoord15().zw, i.texcoord16().xy, i.texcoord14().xy,
                                        wetRough, blood);
        float rough = lerp(d4Sample(roughness, view.uv0.xy).x, d4Sample(tex113, i.texcoord13().zw).x, gem) * 1.5;
        s.roughness = wetRough * d4BloodiedRoughness(rough, blood);
        return s;
    }
};

/// `treasure_goblin_crafting`: crafting stuff swirling around the cylinder (tex159, read
/// three times along a flow, tex88), its own detail normal (tex52) over the base one, a
/// green over the albedo by overlay, lit gold on the swirl's peaks; the blood map is tex160.
public struct GoblinCrafting : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        GoblinView view = goblinView(i);
        float2 cyl = heroCylinderUv(view.obj.xyz);
        float folded = d4SeamlessTurns(cyl.x);
        float2 grad = float2(folded, cyl.y);
        float2 gradX = d4DdxCoarse(grad), gradY = d4DdyCoarse(grad);

        float time = d4Time(), scroll = d4FrostScroll();
        float2 flow = d4Sample(tex88, float2(time * -0.00499999989 + i.texcoord11().z * 0.300000012,
                                             time * -0.00499999989 + i.texcoord11().w * 0.300000012)).xy;
        float warp = tex159.SampleGrad(d4Sampler0, cyl * 2.0, gradX, gradY).x * 0.699999988;
        float vScroll = (cyl.y + time * 0.0120000001) + scroll;
        float uScroll = (cyl.x + time * 0.0500000007) + scroll;
        float2 distort = float2((i.texcoord11().z - 0.5) + flow.x, (i.texcoord11().w - 0.5) + flow.y);
        float2 uvSwirl = float2((((uScroll * 4.0) + i.texcoord10().x * 0.5) + distort.x) + warp,
                                (((vScroll * 10.0) + i.texcoord10().y * 0.5) + distort.y) + warp);
        float swirl = tex159.SampleGrad(d4Sampler0, uvSwirl, gradX, gradY).x;
        float2 uvDetail = float2(((time * 0.00999999978 + cyl.x) + scroll) + warp, ((time * 0.00999999978 + cyl.y) + scroll) + warp);

        // The detail normal over the base one (whiteout), taken in by the swirl.
        float3 baseN = d4UnpackNormal(d4Sample(normal, i.texcoord13().xy).xy);
        float4 detailMap = d4Sample(tex52, uvDetail);
        float2 detailXy = detailMap.xy * 2.0 - 1.0;
        float3 detailN = float3(detailMap.x * 10.0 - 5.0, detailMap.y * 10.0 - 5.0, (d4NormalZ(detailXy) - 1.0) * 5.0 + 1.0);
        float3 whiteout = normalize(float3(detailN.z * baseN.x + detailN.x * baseN.z, detailN.z * baseN.y + detailN.y * baseN.z,
                                           detailN.z * baseN.z));
        float3 nv = mul((whiteout - baseN) * clamp(swirl * 2.0 + 1.0, 0.0, 1.0) + baseN, view.tbn);
        float3 nvBase = mul(baseN, view.tbn);
        float shade = d4Pow(1.0 - abs(dot(view.v, normalize((nvBase - view.g) * 0.400000006 + view.g))), 0.400000006);
        float invShade = 1.0 - shade;

        float sparkle = tex159.SampleGrad(d4Sampler0, float2(((vScroll * 5.0) + uScroll) + distort.x, distort.y + vScroll * 10.0),
                                          gradX, gradY).x;
        float glints = saturate(d4Pow(sparkle, 0.300000012) * exp2(log2(invShade)));
        float peaks = clamp(d4Pow(swirl, 3.5), 0.0, 1.0);
        float3 glintShift = glints * float3(-0.038745, -0.100338, 0.00012600003);
        float3 green = glintShift + float3(0.039947, 0.108711, 0.000367);
        float3 lit = float3(peaks * (0.24450499 - glintShift.x) + green.x, peaks * (0.47083598 - glintShift.y) + green.y,
                            green.z - peaks * green.z);

        float3 albedoMap = d4Sample(albedo, i.texcoord11().zw).xyz;
        float3 overlay;
        overlay.x = lit.x > 0.5 ? 1.0 - ((1.0 - lit.x) * 2.0) * (1.0 - albedoMap.x) : (lit.x * 2.0) * albedoMap.x;
        overlay.y = lit.y > 0.5 ? 1.0 - ((1.0 - lit.y) * 2.0) * (1.0 - albedoMap.y) : (lit.y * 2.0) * albedoMap.y;
        overlay.z = lit.z > 0.5 ? 1.0 - ((1.0 - lit.z) * 2.0) * (1.0 - albedoMap.z) : (lit.z * 2.0) * albedoMap.z;

        float glow = saturate(swirl * 2.0) * clamp(d4Pow(invShade, 0.300000012), 0.100000001, 1.0);
        float rim = shade * (swirl * 2.0);
        float3 plain = ((lit - overlay) + glow * float3(0.715466 - lit.x, 1.0 - lit.y, 0.031551 - lit.z)) * glints + overlay;
        float3 dyed = saturate(rim) * (albedoMap * green - overlay) + overlay;
        float3 based = clamp(rim * rim, 0.0, 0.200000003) * (lit - dyed) + dyed;

        GoblinTreasure treasure;
        treasure.color = mat(UseBaseGoblinColor) > 0.5 ? based : plain;
        treasure.mask = glow * shade;
        treasure.metal = d4Sample(metal, i.texcoord11().xy).x;
        float wetRough, blood;
        D4ActorSurface s = goblinFinish(i, view, nv, treasure, tex160, i.texcoord12().xy, i.texcoord13().zw, i.texcoord12().zw,
                                        wetRough, blood);
        s.roughness = wetRough * d4BloodiedRoughness(d4Sample(roughness, view.uv0.xy).x, blood);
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

/// `treasure_goblin_resplendent`: the parallax iridescence's pieces (a distorted alpha
/// noise, two bump-offset reads of a pattern, a gradient ramp by a noisy fresnel) as a
/// jewelled layer on the albedo, under a sky by height and a fixed light, over a gradient
/// (tex90) read by a sheen; two parallaxed detail normals (tex48 drifting, tex49) on the
/// base one.
public struct GoblinResplendent : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        GoblinView view = goblinView(i);
        float3 tanView = goblinTangentView(view);
        float invViewLen = rsqrt(dot(tanView, tanView));

        // Two detail normals read along the view, the first drifting unless the base colour is used.
        float2 drift = float2(d4Time() * -0.1, d4Time() * -0.05);
        float2 uvDetail1 = d4MatTexTransform(D4_MATTEX_GOBLIN_DETAIL,
                                             float2(view.uv0.x - (tanView.x * 0.075) * invViewLen,
                                                    (tanView.y * 0.075) * invViewLen + view.uv0.y));
        float2 uvDetail2 = d4MatTexTransform(D4_MATTEX_GOBLIN_DETAIL,
                                             float2(view.uv0.x - (tanView.x * 0.22500001) * invViewLen,
                                                    (tanView.y * 0.22500001) * invViewLen + view.uv0.y));
        float4 detailMap1 = d4Sample(tex48, float2((drift.x - mat(UseBaseGoblinColor) * drift.x) + uvDetail1.x * 5.0,
                                                   (drift.y - mat(UseBaseGoblinColor) * drift.y) + uvDetail1.y * 5.0));
        float4 detailMap2 = d4Sample(tex49, uvDetail2);
        float2 detail1 = detailMap1.xy * 2.0 - 1.0, detail2 = detailMap2.xy * 2.0 - 1.0;
        float detailZ1 = d4NormalZ(detail1);
        float detailZ2 = d4NormalZ(detail2);
        float3 nvBase = mul(d4UnpackNormal(d4Sample(normal, i.texcoord14().xy).xy), view.tbn);
        float3 base = (nvBase - view.g) * 0.5 + view.g;
        float3 n = normalize(float3((base.x - 2.4) + (detailMap2.x + detailMap1.x) * 2.4,
                                    (base.y - 2.4) + (detailMap2.y + detailMap1.y) * 2.4,
                                    (base.z + 2.0) + ((detailZ1 - 2.0) + detailZ2) * 1.2));
        float3 nv = mul(n, view.tbn);

        // The jewels: the parallax iridescence's distortion, alpha noise and bumps.
        float2 distortXy = d4SampleWith(tex105, uvNoiseSampler, i.texcoord14().zw).xy * 2.0 - 1.0;
        float2 lean = float2(((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength)) * d4ActorUvClock() +
                                 nv.x * 3.0,
                             ((mat(UVDistortion1VStrength) * distortXy.y) * mat(UVDistortionGlobalStrength)) * d4ActorUvClock() +
                                 nv.y * 3.0);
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
        float alphaNoise = saturate((d4SampleWith(tex98, uvNoiseSampler, uvNoise2).x * mat(AlphaNoiseMultiplier)) *
                                    d4SampleWith(tex97, uvNoiseSampler, uvNoise1).x);
        bool cylinder = mat(CustomGradientIridescentUVType) == 1.0;
        float2 uvPattern = cylinder ? heroCylinderUv(view.obj.xyz) : view.uv0.xy;
        float2 uvGradient = cylinder ? float2(d4BoundsAngle(view.obj), 1.0 - d4BoundsAt(view.obj, 2)) : view.uv0.xy;
        float2 uvBump = d4MatTexTransform(D4_MATTEX_BUMP, uvPattern);
        float3 leant = (view.g - nv) * mat(FresnelVertexNormalInfluence) + nv;
        float leanFresnel = d4Pow(1.0 - dot(view.v, normalize(leant)), mat(IridescentFresnelPower));
        float offsetA = leanFresnel * (mat(BumpHeight) - 0.25), offsetB = leanFresnel * bump;
        float bumpA = d4Sample(tex202, float2((uvBump.x + 0.25) + (offsetA * tanView.x) * invViewLen,
                                              (uvBump.y + 0.25) - (offsetA * tanView.y) * invViewLen)).x;
        float bumpB = d4Sample(tex202, float2((offsetB * tanView.x) * invViewLen + uvBump.x,
                                              uvBump.y - (offsetB * tanView.y) * invViewLen)).x;
        float3 albedoMap = d4Sample(albedo, i.texcoord11().zw).xyz;
        float peakYz = albedoMap.y < albedoMap.z ? albedoMap.z : albedoMap.y;
        float peak = exp2(log2(albedoMap.x < peakYz ? peakYz : albedoMap.x));
        float layer = max(alphaNoise * 0.5, peak + (bumpB + bumpA) * 2.0);

        // The gradient ramp by the final normal's fresnel and a noise, over the tinted albedo.
        float3 nvUnit = normalize(nv);
        float nvDotV = dot(view.v, nvUnit);
        float noise = d4Sample(tex98, d4MatTexTransform(D4_MATTEX_GRADIENT_NOISE, uvPattern)).x * mat(GradientNoiseStrength);
        float shift = mat(GradientShiftStrength) * (d4Pow(1.0 - nvDotV, mat(IridescentFresnelPower)) + noise);
        float grad = d4Sample(tex107, d4MatTexTransform(D4_MATTEX_GRADIENT, uvGradient)).x;
        float3 ramp = d4Sample(tex89, float2(shift, shift)).xyz;
        float rampYz = ramp.y < ramp.z ? ramp.z : ramp.y;
        float weight = d4Pow(grad, 0.25) * (ramp.x < rampYz ? rampYz : ramp.x);
        float3 tinted = (mat(Emissive2ColorMultiplier) * layer) * albedoMap;
        float3 jewel = weight * (ramp - tinted) + tinted;

        // A sky by height and the base normal's facing, where the fresnel is; then the metal.
        float height = 1.0 - view.obj.z / (d4BoundsMax().z - d4BoundsMin().z);
        float skyFresnel = exp2(log2(1.0 - abs(dot(view.v, normalize(base)))));
        float3 top = float3(0.476177 - skyFresnel * 0.439148, 0.042987 - skyFresnel * 0.039684,
                            0.84337 - skyFresnel * 0.75185204);
        float3 bottom = float3(0.965815 - skyFresnel * 0.726987, 0.329729 - skyFresnel * 0.31366098,
                               1.0 - skyFresnel * 0.55767703);
        float3 sky = (top - bottom) * height + bottom;
        float fresnel = d4ActorFresnel(nvDotV, mat(FresnelDoubleSided), 0.5, 1.2);
        float3 shaded = (sky * jewel - jewel) * fresnel + jewel;
        float metalMap = d4Sample(metal, i.texcoord11().xy).x;
        float3 metalMix = metalMap * (albedoMap - shaded) + shaded;

        // A fixed light, (1, 0, 3) of the object's frame, in view space; the gradient by a sheen.
        float3x4 worldMat = d4World();
        float3 lightWorld = float3(mad(worldMat[0].z, 0.94868326, worldMat[0].x * 0.31622776),
                                   mad(worldMat[1].z, 0.94868326, worldMat[1].x * 0.31622776),
                                   mad(worldMat[2].z, 0.94868326, worldMat[2].x * 0.31622776));
        float4x4 viewMat = d4View();
        float3 light = float3(mad(viewMat[0].z, lightWorld.z, mad(viewMat[0].y, lightWorld.y, viewMat[0].x * lightWorld.x)),
                              mad(viewMat[1].z, lightWorld.z, mad(viewMat[1].y, lightWorld.y, viewMat[1].x * lightWorld.x)),
                              mad(viewMat[2].z, lightWorld.z, mad(viewMat[2].y, lightWorld.y, viewMat[2].x * lightWorld.x)));
        float nDotL = dot(light, view.g);
        float3 halfway = normalize((view.vd - light) * 0.5 + light);
        float3 sheenN = normalize(normalize(float3((base.x - 0.6) + detailMap1.x * 1.2, (base.y - 0.6) + detailMap1.y * 1.2,
                                                   (base.z + 0.5) + (detailZ1 - 1.0) * 0.6)));
        float sheen = exp2(log2(1.0 - dot(halfway, sheenN)));
        float gradU = (sheen + d4Sample(tex98, d4MatTexTransform(D4_MATTEX_GRADIENT_NOISE, uvGradient)).x) * 0.6;
        float3 gradient = d4Sample(tex90, float2(gradU, gradU)).xyz;
        float upper = saturate(d4Pow((1.0 - fresnel) + height * 0.3, 3.0) * 0.2);
        float lit = max(upper, d4Pow(nDotL, 0.9) * fresnel);
        float glow = clamp(saturate(upper * d4Pow(nDotL, 0.4)), 0.0, 1.0);

        GoblinTreasure treasure;
        treasure.color = saturate(lit) * (metalMix - gradient) + gradient;
        treasure.mask = lerp(glow * 19.9 + 0.1, glow * 7.9 + 0.1, mat(UseBaseGoblinColor));
        treasure.metal = metalMap;
        float wetRough, blood;
        D4ActorSurface s = goblinFinish(i, view, nv, treasure, tex159, i.texcoord15().xy, i.texcoord16().zw, i.texcoord13().xy,
                                        wetRough, blood);
        s.roughness = wetRough * d4BloodiedRoughness(d4Sample(roughness, view.uv0.xy).x, blood);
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
                   (d4Sample(tex86, uvMask).x * 0.75 + 0.25);
    return mat(TranslucencyColorHero).xyz * amount;
}

public struct GoblinObolTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i) { return goblinJellyTranslucency(i.texcoord13().zw); }
};

/// The jelly goblins' finish: blood on the colour, the hit flash, the vertex colour,
/// wetness, a grey coat, darker once dead, the highlight, then the override colour on the
/// rim; @p flashNormal is the normal the hit flash's fresnel takes, @p emission the emission before
/// blood dims it. The coat roughens and unmetals too; no dither, the alpha 0.95.
D4ActorSurface goblinJellyFinish(D4Interpolants i, GoblinView view, float3 flashNormal, float3 viewNormal, float3 color, float emission,
                                 float metalMap, float coat, float2 uvAo)
{
    float flash = d4HitFlashFresnel(flashNormal, view.g, view.vd);

    float blood = d4ActorBlood(tex159, view.obj, mat(BloodinessBias), mat(BloodColor).w);
    D4ActorHitFlash hit = D4ActorHitFlash(flash, view.p);
    float metalness = metalMap - metalMap * blood;
    float glow = d4ActorRimGlow(normalize(viewNormal), d4BoundsHeight(view.obj));
    float4 over = d4ActorOverrideColor();

    color = lerp(color, mat(BloodColor).xyz, blood);
    float wet = d4ActorWetness();
    color = hit.over(color);
    color = mat(UseVertexColor) > 0.5 ? color * ((i.color0().xyz - 1.0) * mat(VertexColorInfluence) + 1.0) : color;
    color = lerp(color * d4WetDarken(metalness, wet), float3(0.267358, 0.363604, 0.38891), coat);
    float3 highlight = d4ActorHighlight(view.nDotV);
    float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());

    D4ActorSurface s;
    s.albedo = lerp(d4DarkenAndHighlight(color, death, highlight), over.xyz, over.w * glow);
    float wetRough = d4WetRoughness(metalness, wet);
    s.roughness = lerp(d4BloodiedRoughness(d4Sample(roughness, view.uv0.xy).x, blood) * wetRough, 0.800000012, coat);
    s.metal = d4FrostedMetal(metalness, coat);
    s.ao = d4Sample(ao, uvAo).x * mat(AOMultiplier);
    s.viewNormal = viewNormal;
    s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                     emission * d4BloodEmissionScale(blood) + hit.emission()) /
                     d4Exposure(tex151, exposureSampler) + glow;
    s.visible = true;
    s.alpha = 0.949999988;
    return s;
}

/// The jelly goblins' crust: a grey coat by the actor's state (CBActor 61.y) where the
/// vertex mask (TEXCOORD10.z) and the cavity (the AO's) leave specks (tex46) toward the
/// top; with it a bumpier normal (tex49 by the position).
struct GoblinCrust
{
    float coat;
    float3 n;
};

GoblinCrust goblinCrust(D4Interpolants i, GoblinView view, float2 baseRaw, float2 baseXy, float baseZ, float ao)
{
    float vertexMask = i.texcoord10().z;
    float edge = d4Pow(saturate((saturate(vertexMask) - 0.349999994) * 2.0), 5.0);
    float cavity = saturate(1.0 - d4Pow(ao, 15.0));
    float low = saturate((vertexMask - 0.100000001) * 2.0);
    float speck = low * d4Sample(tex46, view.obj.xy * 1.25).x;
    float crust = d4Sample(tex46, view.obj.xy * 2.5).x * saturate(cavity * edge + edge) + (low * 0.699999988) * (speck * speck);
    float top = saturate(d4Pow(d4BoundsAt(view.obj, 2) * 1.25, 10.0));
    float scroll = d4FrostScroll();
    float flake = d4Sample(tex46, float2(mad(view.uv0.x, 2.0, scroll), mad(view.uv0.y, 2.0, scroll))).x;

    GoblinCrust o;
    o.coat = d4ActorSurfaceState().y * saturate((flake * crust) * top);
    o.n = d4FrostNormalFromRaw(baseRaw, baseXy, baseZ, o.coat, view.obj);
    return o;
}

/// `treasure_goblin_obol`: a ramp (tex89) read by two distorted, bump-offset noises (tex100,
/// tex99) and a fresnel, as albedo and emissive mask, under the crust; translucent.
public struct GoblinObol : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        GoblinView view = goblinView(i);
        float2 cyl = float2(d4BoundsAngle(view.obj), 1.0 - d4BoundsAt(view.obj, 2));
        bool own = mat(FlowGemUVMethod) == 1.0;
        float2 distortXy = d4SampleWith(tex105, uvNoiseSampler,
                                        d4MatTexTransform(D4_MATTEX_GOBLIN_DISTORTION,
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
        float2 uv2 = d4MatTexTransform(D4_MATTEX_GOBLIN_NOISE2, own ? i.texcoord12().xy : cyl);
        float2 uvNoise2 = float2((uv2.x + mat(UVDistortionNoise3Strength) * lean.x) + (offset2 * tanView.x) * invViewLen,
                                 (uv2.y + mat(UVDistortionNoise3Strength) * lean.y) - (offset2 * tanView.y) * invViewLen);
        float noise = saturate(mat(AlphaNoiseMultiplier) * (d4SampleWith(tex99, uvNoiseSampler, uvNoise2).x +
                                                             d4SampleWith(tex100, uvNoiseSampler, uvNoise1).x));
        float fresColor = saturate(saturate(d4Pow(1.0 - view.nDotV, mat(FresnelPowerColor)) * mat(FresnelSlopeColor)) +
                                   mat(FresnelBias));
        float rampAt = noise + fresColor;
        float3 ramp = d4SampleWith(tex89, rampSampler, float2(rampAt, rampAt)).xyz;

        float4 normalMap = d4Sample(normal, i.texcoord12().zw);
        float2 baseRaw = normalMap.xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 nvBase = mul(float3(baseXy, baseZ), view.tbn);
        GoblinCrust crust = goblinCrust(i, view, baseRaw, baseXy, baseZ, d4Sample(ao, i.texcoord11().zw).x);
        float3 nv = mul(crust.n, view.tbn);

        // The emissive map by its fresnel, and the emissive colour.
        float mask = mat(Emissive) * saturate(rampAt);
        float emMap = d4ActorEmissiveMap(i.texcoord14().xy, view.nDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? cyl : i.texcoord15().xy;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        return goblinJellyFinish(i, view, nvBase, nv, lerp(ramp, emColor, mat(EmissiveColorLerp) * mask + emMap),
                                 (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier),
                                 d4Sample(metal, i.texcoord11().xy).x, crust.coat, i.texcoord11().zw);
    }
};

public struct GoblinGelatinousTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i) { return goblinJellyTranslucency(i.texcoord14().xy); }
};

/// `treasure_goblin_gelatinous`: a ramp (tex89) read by two distorted, bump-offset noises
/// (tex100, tex99) off the fresnel and a fresnel of the normal, plus the albedo's colour
/// turned to a hue, under the crust; the ramp's place is the emissive mask; translucent.
public struct GoblinGelatinous : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        GoblinView view = goblinView(i);
        float2 cyl = float2(d4BoundsAngle(view.obj), 1.0 - d4BoundsAt(view.obj, 2));
        bool own = mat(FlowGemUVMethod) == 1.0;
        float2 distortXy = d4SampleWith(tex105, uvNoiseSampler,
                                        d4MatTexTransform(D4_MATTEX_GOBLIN_DISTORTION,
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
        float noise = saturate(mat(AlphaNoiseMultiplier) * (d4SampleWith(tex99, uvNoiseSampler, uvNoise2).x +
                                                             d4SampleWith(tex100, uvNoiseSampler, uvNoise1).x));
        float fresColor = saturate(d4Pow(1.0 - view.nDotV, mat(FresnelPowerColor)) * mat(FresnelSlopeColor));

        float4 normalMap = d4Sample(normal, i.texcoord13().xy);
        float2 baseRaw = normalMap.xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = d4NormalZ(baseXy);
        float3 nvBase = mul(float3(baseXy, baseZ), view.tbn);
        float3 leant = (view.g - nvBase) * mat(FresnelVertexNormalInfluence) + nvBase;
        float fresnel = d4ActorFresnel(dot(view.v, normalize(leant)), mat(FresnelDoubleSided), mat(FresnelPower),
                                       mat(FresnelSlope));
        float rampAt = saturate((noise - noise * fresColor) * 1.25) + fresnel;
        float3 ramp = d4SampleWith(tex89, rampSampler, float2(rampAt, rampAt)).xyz;

        // The albedo's saturation and peak, at the material's hue.
        float3 albedoMap = d4Sample(albedo, i.texcoord11().zw).xyz;
        bool zAboveY = albedoMap.y < albedoMap.z;
        float hi = zAboveY ? albedoMap.z : albedoMap.y, lo = zAboveY ? albedoMap.y : albedoMap.z;
        bool hiAboveX = albedoMap.x < hi;
        float peak = hiAboveX ? hi : albedoMap.x;
        float least = min(hiAboveX ? albedoMap.x : hi, lo);
        float3 tint = d4HsvToRgb(float3(mat(HSVHueShift), ((peak - least) / (peak + kD4FloatEpsilon)) * 0.050000012 + 0.75, peak * 0.5));

        GoblinCrust crust = goblinCrust(i, view, baseRaw, baseXy, baseZ, d4Sample(ao, i.texcoord12().xy).x);
        float3 nv = mul(crust.n, view.tbn);
        return goblinJellyFinish(i, view, nvBase, nv, ramp + tint, mat(Emissive) * rampAt, d4Sample(metal, i.texcoord11().xy).x,
                                 crust.coat, i.texcoord12().xy);
    }
};
