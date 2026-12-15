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
    GoblinView w;
    w.p = i.viewPosition();
    w.g = i.viewNormal();
    w.t = i.viewTangent();
    w.obj = i.texcoord7();
    w.uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
    w.v0 = -w.p;
    w.vd = normalize(w.v0);
    w.v = normalize(w.vd);
    w.gn = normalize(w.g);
    w.nDotV = dot(w.v, w.gn);
    w.c = cross(w.g, w.t.xyz);
    w.bitangent = w.c * w.t.w;
    w.tbn = float3x3(w.t.xyz, w.bitangent, w.g);
    return w;
}

/// The view vector in the tangent frame, the bitangent's x term reassociated as the game's.
float3 goblinTangentView(GoblinView w)
{
    return float3(mad(w.t.z, w.v0.z, mad(w.t.y, w.v0.y, w.t.x * w.v0.x)),
                  mad(w.bitangent.z, w.v0.z, mad(w.bitangent.y, w.v0.y, (w.t.w * w.v0.x) * w.c.x)),
                  mad(w.g.z, w.v0.z, mad(w.g.y, w.v0.y, w.g.x * w.v0.x)));
}

/// The finish: the treasure toward the emissive colour, blood, the override colour on
/// the rim, the hit flash and wetness, darker once dead, and the highlight. The roughness
/// is the caller's, times @p wetRough; @p blood is the blood's amount.
D4ActorSurface goblinFinish(D4Interpolants i, GoblinView w, float3 nv, GoblinTreasure x, Texture2D<float4> bloodMap,
                            float2 uvEmissive, float2 uvEmissiveColor, float2 uvAo, out float wetRough, out float blood)
{
    float3 hn = float3(nv.z * w.g.x + nv.x * w.g.z, nv.z * w.g.y + nv.y * w.g.z, nv.z * w.g.z);
    float3 flashN = (normalize(hn) - w.g) * mat(HitFlashNormalMapInfluence) + w.g;
    float flash = saturate(exp2(log2(abs(dot(w.vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

    float emFresnel = d4ActorFresnel(w.nDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
    float emMap = d4Sample(tex201, uvEmissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
    float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(w.obj), 1.0 - d4BoundsAt(w.obj, 2))
                                                        : uvEmissiveColor;
    float emLerp = mat(EmissiveColorLerp) * x.mask + emMap;
    float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                     : mat(EmissiveColor).xyz;

    blood = d4ActorBlood(bloodMap, w.obj, mat(BloodinessBias), mat(BloodColor).w);
    float4 hf = d4HitFlash();
    float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
    float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
    float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
    float metalness = x.metal - x.metal * blood;
    float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(w.obj));
    float4 over = d4ActorOverrideColor();

    float3 color = lerp(x.color, emColor, emLerp);
    color = lerp(color, mat(BloodColor).xyz, blood);
    color = lerp(color, over.xyz, over.w * glow);
    float flashMix = saturate(flashBoosted);
    float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
    float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
    float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
    float proximity = d4HitProximity(w.p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
    float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
    color = (proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color) * wetDarken;
    float3 highlight = d4HighlightColor() * exp2(log2(1.0 - w.nDotV) * mat(ChrHighlightFresnelPower));
    float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
    float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));

    D4ActorSurface s;
    s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
    wetRough = wet * (metalness * 0.108000003 - 0.360000014) + 1.0;
    s.roughness = 0.0;
    s.metal = saturate(metalness * 1.20000005);
    s.ao = d4Sample(ao, uvAo).x * mat(AOMultiplier);
    s.viewNormal = nv;
    s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                     (proximity * flashBoosted + glow) +
                         ((mat(EmissiveTextureMultiplier) * (x.mask + emMap)) * mat(EmissiveMultiplier)) *
                             (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017)) /
                 d4Exposure(tex151, exposureSampler);
    s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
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
        GoblinView w = goblinView(i);
        float2 uvAlbedo = i.texcoord12().xy;
        float rim = exp2(log2(1.0 - abs(w.nDotV)));
        float edge = exp2(log2(1.0 - rim) * 3.0);

        // The leaf's normal over the base normal (taken toward the geometric one in
        // tangent space), then toward the geometric one again, by the edge.
        float2 nl = d4Sample(tex47, uvAlbedo).xy * 2.0 - 1.0;
        float3 leaf = mul(float3(nl, sqrt(max(1.0 - nl.x * nl.x - nl.y * nl.y, 0.0))), w.tbn);
        float2 nb = d4Sample(normal, i.texcoord14().xy).xy * 2.0 - 1.0;
        float3 blend = (float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0))) - w.g) * 0.300000012 + w.g;
        float3 n = normalize((leaf - blend) * edge + blend);
        float3 nv = mul(((n - w.g) * edge + w.g) * w.g, w.tbn);

        // Where the surface faces down, by the blended and the geometric normals.
        float down = dot(float3(0.0, -1.0, 0.0), blend);
        float down2 = down * down;
        float under = exp2(log2(1.0 - abs(dot(float3(0.0, -1.0, 0.0), w.gn))));
        float emMask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? w.uv0.zw : w.uv0.xy).x;
        float underMask = saturate(emMask * under);

        // Glints: a noise times itself parallaxed along the view.
        float2 uv2 = uvAlbedo * 2.0;
        float3 tv = goblinTangentView(w);
        float r = rsqrt(dot(tv, tv));
        float2 uvParallax = float2(uv2.x - (tv.x * 0.00749999983) * r, (tv.y * 0.00749999983) * r + uv2.y);
        float facingDown = min(max(down2, 0.0399999991), 1.0);
        float glint = ((d4Sample(tex46, uv2).x * 10.0) * d4Sample(tex46, uvParallax).x) * exp2(log2(facingDown) * 1.29999995);

        float2 gold = float2(0.835528016 - underMask * 0.546712041, 0.409826010 - underMask * 0.306192) * saturate(under);
        float3 tint = d4Sample(tex11, i.texcoord14().zw).xyz;
        float3 tinted = float3((tint.x - gold.x) * down2 + gold.x, (tint.y - gold.y) * down2 + gold.y, tint.z * down2);
        float3 hsv = d4RgbToHsv(tinted);
        float3 albedoMap = d4Sample(albedo, uvAlbedo).xyz;
        float peak = albedoMap.y < albedoMap.z ? albedoMap.z : albedoMap.y;
        peak = albedoMap.x < peak ? peak : albedoMap.x;
        float skin = (d4Sample(tex145, i.texcoord12().zw).x - 1.0) * mat(SkinMaskAmount) + 1.0;

        GoblinTreasure x;
        x.color = lerp(d4HsvToRgb(float3(hsv.x, hsv.y, (hsv.z - peak) * skin + peak)), tint, saturate(glint));
        x.mask = exp2(log2(w.obj.z / (d4BoundsMax().z - d4BoundsMin().z)) * 0.300000012) *
                 ((glint + facingDown) + (emMask * 2.0) * exp2(log2(rim) * 4.0));
        x.metal = skin;
        float wetRough, blood;
        D4ActorSurface s = goblinFinish(i, w, nv, x, tex159, i.texcoord13().xy, i.texcoord14().zw, i.texcoord13().zw, wetRough, blood);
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
        GoblinView w = goblinView(i);
        float noise = d4Sample(tex98, i.texcoord14().zw).x;
        float gem = noise / ((1.0 / mat(GoblinNoiseBias) - 2.0) * (1.0 - noise) + 1.0);

        float2 ng = d4Sample(tex48, i.texcoord12().zw).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, i.texcoord15().xy).xy * 2.0 - 1.0;
        float3 n = lerp(float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0))),
                        float3(ng, sqrt(max(1.0 - ng.x * ng.x - ng.y * ng.y, 0.0))), gem);
        float3 nv = mul(n, w.tbn);

        // The bag: a steep falloff from above the bounds' top to below their bottom.
        float range = d4BoundsMax().z - d4BoundsMin().z;
        float fall = saturate((w.obj.z - (range * 0.5 + d4BoundsMax().z)) / ((d4BoundsMin().z - 1.60000002) - d4BoundsMax().z));
        float steep = exp2(log2(fall * fall * (3.0 - fall * 2.0)) * 10.0);
        float bag = mat(GoblinIsBag) > 0.5 ? steep / (1.0 - (1.0 - steep) * 0.888888836) : 0.0;

        float3 bagColor = d4Sample(tex11, i.texcoord16().xy).xyz;
        float3 hsv = d4RgbToHsv(d4Sample(tex13, i.texcoord16().zw).xyz);
        float3 gemColor = d4HsvToRgb(float3(hsv.x + mat(GoblinColorHueShift), hsv.y, hsv.z));
        float emMask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? w.uv0.zw : w.uv0.xy).x;

        GoblinTreasure x;
        x.color = lerp(lerp(d4Sample(albedo, i.texcoord13().xy).xyz, gemColor, gem), bagColor, bag);
        x.mask = emMask + (bag * 10.0) * bagColor.y;
        x.metal = d4Sample(metal, i.texcoord12().xy).x;
        float wetRough, blood;
        D4ActorSurface s = goblinFinish(i, w, nv, x, tex159, i.texcoord15().zw, i.texcoord16().xy, i.texcoord14().xy, wetRough, blood);
        float rough = lerp(d4Sample(roughness, w.uv0.xy).x, d4Sample(tex113, i.texcoord13().zw).x, gem) * 1.5;
        s.roughness = wetRough * lerp(rough, 0.100000001, blood);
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
        GoblinView w = goblinView(i);
        float2 cyl = heroCylinderUv(w.obj.xyz);
        float folded = frac(cyl.x);
        folded = (folded < 0.75 ? 0.0 : 1.0) * (folded * -2.0 + 1.5) + folded;
        folded = (folded > 0.25 ? 0.0 : 1.0) * (folded * -2.0 + 0.5) + folded;
        float2 grad = float2(folded, cyl.y);
        float2 gx = d4DdxCoarse(grad), gy = d4DdyCoarse(grad);

        float time = d4Time(), scroll = d4FrostScroll();
        float2 flow = d4Sample(tex88, float2(time * -0.00499999989 + i.texcoord11().z * 0.300000012,
                                             time * -0.00499999989 + i.texcoord11().w * 0.300000012)).xy;
        float warp = tex159.SampleGrad(d4Sampler0, cyl * 2.0, gx, gy).x * 0.699999988;
        float vs = (cyl.y + time * 0.0120000001) + scroll;
        float us = (cyl.x + time * 0.0500000007) + scroll;
        float2 distort = float2((i.texcoord11().z - 0.5) + flow.x, (i.texcoord11().w - 0.5) + flow.y);
        float2 uvSwirl = float2((((us * 4.0) + i.texcoord10().x * 0.5) + distort.x) + warp,
                                (((vs * 10.0) + i.texcoord10().y * 0.5) + distort.y) + warp);
        float swirl = tex159.SampleGrad(d4Sampler0, uvSwirl, gx, gy).x;
        float2 uvDetail = float2(((time * 0.00999999978 + cyl.x) + scroll) + warp, ((time * 0.00999999978 + cyl.y) + scroll) + warp);

        // The detail normal over the base one (whiteout), taken in by the swirl.
        float2 nb = d4Sample(normal, i.texcoord13().xy).xy * 2.0 - 1.0;
        float3 b = float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0)));
        float4 dm = d4Sample(tex52, uvDetail);
        float2 nd = dm.xy * 2.0 - 1.0;
        float3 d = float3(dm.x * 10.0 - 5.0, dm.y * 10.0 - 5.0, (sqrt(max(1.0 - nd.x * nd.x - nd.y * nd.y, 0.0)) - 1.0) * 5.0 + 1.0);
        float3 r = normalize(float3(d.z * b.x + d.x * b.z, d.z * b.y + d.y * b.z, d.z * b.z));
        float3 nv = mul((r - b) * clamp(swirl * 2.0 + 1.0, 0.0, 1.0) + b, w.tbn);
        float3 bv = mul(b, w.tbn);
        float shade = exp2(log2(1.0 - abs(dot(w.v, normalize((bv - w.g) * 0.400000006 + w.g)))) * 0.400000006);
        float inv = 1.0 - shade;

        float sparkle = tex159.SampleGrad(d4Sampler0, float2(((vs * 5.0) + us) + distort.x, distort.y + vs * 10.0), gx, gy).x;
        float glints = saturate(exp2(log2(sparkle) * 0.300000012) * exp2(log2(inv)));
        float peaks = clamp(exp2(log2(swirl) * 3.5), 0.0, 1.0);
        float3 k = glints * float3(-0.038745, -0.100338, 0.00012600003);
        float3 green = k + float3(0.039947, 0.108711, 0.000367);
        float3 lit = float3(peaks * (0.24450499 - k.x) + green.x, peaks * (0.47083598 - k.y) + green.y, green.z - peaks * green.z);

        float3 alb = d4Sample(albedo, i.texcoord11().zw).xyz;
        float3 overlay;
        overlay.x = lit.x > 0.5 ? 1.0 - ((1.0 - lit.x) * 2.0) * (1.0 - alb.x) : (lit.x * 2.0) * alb.x;
        overlay.y = lit.y > 0.5 ? 1.0 - ((1.0 - lit.y) * 2.0) * (1.0 - alb.y) : (lit.y * 2.0) * alb.y;
        overlay.z = lit.z > 0.5 ? 1.0 - ((1.0 - lit.z) * 2.0) * (1.0 - alb.z) : (lit.z * 2.0) * alb.z;

        float glow = saturate(swirl * 2.0) * clamp(exp2(log2(inv) * 0.300000012), 0.100000001, 1.0);
        float rim = shade * (swirl * 2.0);
        float3 plain = ((lit - overlay) + glow * float3(0.715466 - lit.x, 1.0 - lit.y, 0.031551 - lit.z)) * glints + overlay;
        float3 dyed = saturate(rim) * (alb * green - overlay) + overlay;
        float3 based = clamp(rim * rim, 0.0, 0.200000003) * (lit - dyed) + dyed;

        GoblinTreasure x;
        x.color = mat(UseBaseGoblinColor) > 0.5 ? based : plain;
        x.mask = glow * shade;
        x.metal = d4Sample(metal, i.texcoord11().xy).x;
        float wetRough, blood;
        D4ActorSurface s = goblinFinish(i, w, nv, x, tex160, i.texcoord12().xy, i.texcoord13().zw, i.texcoord12().zw, wetRough, blood);
        s.roughness = wetRough * lerp(d4Sample(roughness, w.uv0.xy).x, 0.100000001, blood);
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
        GoblinView w = goblinView(i);
        float3 tv = goblinTangentView(w);
        float rs = rsqrt(dot(tv, tv));

        // Two detail normals read along the view, the first drifting unless the base colour is used.
        float2 drift = float2(d4Time() * -0.1, d4Time() * -0.05);
        float2 uvD1 = d4MatTexTransform(D4_MATTEX_GOBLIN_DETAIL, float2(w.uv0.x - (tv.x * 0.075) * rs, (tv.y * 0.075) * rs + w.uv0.y));
        float2 uvD2 = d4MatTexTransform(D4_MATTEX_GOBLIN_DETAIL, float2(w.uv0.x - (tv.x * 0.22500001) * rs, (tv.y * 0.22500001) * rs + w.uv0.y));
        float4 d1 = d4Sample(tex48, float2((drift.x - mat(UseBaseGoblinColor) * drift.x) + uvD1.x * 5.0,
                                           (drift.y - mat(UseBaseGoblinColor) * drift.y) + uvD1.y * 5.0));
        float4 d2 = d4Sample(tex49, uvD2);
        float2 n1 = d1.xy * 2.0 - 1.0, n2 = d2.xy * 2.0 - 1.0;
        float z1 = sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0));
        float z2 = sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0));
        float2 nb = d4Sample(normal, i.texcoord14().xy).xy * 2.0 - 1.0;
        float3 bv = mul(float3(nb, sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0))), w.tbn);
        float3 base = (bv - w.g) * 0.5 + w.g;
        float3 n = normalize(float3((base.x - 2.4) + (d2.x + d1.x) * 2.4, (base.y - 2.4) + (d2.y + d1.y) * 2.4,
                                    (base.z + 2.0) + ((z1 - 2.0) + z2) * 1.2));
        float3 nv = mul(n, w.tbn);

        // The jewels: the parallax iridescence's distortion, alpha noise and bumps.
        float2 dd = d4SampleWith(tex105, uvNoiseSampler, i.texcoord14().zw).xy * 2.0 - 1.0;
        float2 lean = float2(((mat(UVDistortion1UStrength) * dd.x) * mat(UVDistortionGlobalStrength)) * d4ActorUvClock() + nv.x * 3.0,
                             ((mat(UVDistortion1VStrength) * dd.y) * mat(UVDistortionGlobalStrength)) * d4ActorUvClock() + nv.y * 3.0);
        float facing = (exp2(log2(1.0 - w.nDotV)) - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
        float h5 = mat(BumpHeight) - 0.5;
        float o2 = h5 * (mat(Noise2BumpOffset) * facing), o1 = h5 * (mat(Noise1BumpOffset) * facing);
        float2 uvN2 = float2((mat(UVDistortionNoise2Strength) * lean.x + i.texcoord13().z) + (o2 * tv.x) * rs,
                             (mat(UVDistortionNoise2Strength) * lean.y + i.texcoord13().w) - (o2 * tv.y) * rs);
        float2 uvN1 = float2((mat(UVDistortionNoise1Strength) * lean.x + i.texcoord12().x) + (o1 * tv.x) * rs,
                             (mat(UVDistortionNoise1Strength) * lean.y + i.texcoord12().y) - (o1 * tv.y) * rs);
        float alphaNoise = saturate((d4SampleWith(tex98, uvNoiseSampler, uvN2).x * mat(AlphaNoiseMultiplier)) *
                                    d4SampleWith(tex97, uvNoiseSampler, uvN1).x);
        bool cylinder = mat(CustomGradientIridescentUVType) == 1.0;
        float2 uvA = cylinder ? heroCylinderUv(w.obj.xyz) : w.uv0.xy;
        float2 uvC = cylinder ? float2(d4BoundsAngle(w.obj), 1.0 - d4BoundsAt(w.obj, 2)) : w.uv0.xy;
        float2 uvT = d4MatTexTransform(D4_MATTEX_BUMP, uvA);
        float3 fn = (w.g - nv) * mat(FresnelVertexNormalInfluence) + nv;
        float lean2 = exp2(log2(1.0 - dot(w.v, normalize(fn))) * mat(IridescentFresnelPower));
        float hq = lean2 * (mat(BumpHeight) - 0.25), hh = lean2 * h5;
        float bumpA = d4Sample(tex202, float2((uvT.x + 0.25) + (hq * tv.x) * rs, (uvT.y + 0.25) - (hq * tv.y) * rs)).x;
        float bumpB = d4Sample(tex202, float2((hh * tv.x) * rs + uvT.x, uvT.y - (hh * tv.y) * rs)).x;
        float3 albedoMap = d4Sample(albedo, i.texcoord11().zw).xyz;
        float peakYz = albedoMap.y < albedoMap.z ? albedoMap.z : albedoMap.y;
        float peak = exp2(log2(albedoMap.x < peakYz ? peakYz : albedoMap.x));
        float layer = max(alphaNoise * 0.5, peak + (bumpB + bumpA) * 2.0);

        // The gradient ramp by the final normal's fresnel and a noise, over the tinted albedo.
        float3 nvn = normalize(nv);
        float nDotVn = dot(w.v, nvn);
        float noise = d4Sample(tex98, d4MatTexTransform(D4_MATTEX_GRADIENT_NOISE, uvA)).x * mat(GradientNoiseStrength);
        float shift = mat(GradientShiftStrength) * (exp2(log2(1.0 - nDotVn) * mat(IridescentFresnelPower)) + noise);
        float grad = d4Sample(tex107, d4MatTexTransform(D4_MATTEX_GRADIENT, uvC)).x;
        float3 ramp = d4Sample(tex89, float2(shift, shift)).xyz;
        float rampYz = ramp.y < ramp.z ? ramp.z : ramp.y;
        float weight = exp2(log2(grad) * 0.25) * (ramp.x < rampYz ? rampYz : ramp.x);
        float3 tinted = (mat(Emissive2ColorMultiplier) * layer) * albedoMap;
        float3 jewel = weight * (ramp - tinted) + tinted;

        // A sky by height and the base normal's facing, where the fresnel is; then the metal.
        float height = 1.0 - w.obj.z / (d4BoundsMax().z - d4BoundsMin().z);
        float f = exp2(log2(1.0 - abs(dot(w.v, normalize(base)))));
        float3 top = float3(0.476177 - f * 0.439148, 0.042987 - f * 0.039684, 0.84337 - f * 0.75185204);
        float3 bottom = float3(0.965815 - f * 0.726987, 0.329729 - f * 0.31366098, 1.0 - f * 0.55767703);
        float3 sky = (top - bottom) * height + bottom;
        float fres = d4ActorFresnel(nDotVn, mat(FresnelDoubleSided), 0.5, 1.2);
        float3 shaded = (sky * jewel - jewel) * fres + jewel;
        float metalMap = d4Sample(metal, i.texcoord11().xy).x;
        float3 metalMix = metalMap * (albedoMap - shaded) + shaded;

        // A fixed light, (1, 0, 3) of the object's frame, in view space; the gradient by a sheen.
        float3x4 wm = d4World();
        float3 lw = float3(mad(wm[0].z, 0.94868326, wm[0].x * 0.31622776), mad(wm[1].z, 0.94868326, wm[1].x * 0.31622776),
                           mad(wm[2].z, 0.94868326, wm[2].x * 0.31622776));
        float4x4 vm = d4View();
        float3 l = float3(mad(vm[0].z, lw.z, mad(vm[0].y, lw.y, vm[0].x * lw.x)), mad(vm[1].z, lw.z, mad(vm[1].y, lw.y, vm[1].x * lw.x)),
                          mad(vm[2].z, lw.z, mad(vm[2].y, lw.y, vm[2].x * lw.x)));
        float nl = dot(l, w.g);
        float3 halfway = normalize((w.vd - l) * 0.5 + l);
        float3 n3 = normalize(normalize(float3((base.x - 0.6) + d1.x * 1.2, (base.y - 0.6) + d1.y * 1.2, (base.z + 0.5) + (z1 - 1.0) * 0.6)));
        float sheen = exp2(log2(1.0 - dot(halfway, n3)));
        float g2 = (sheen + d4Sample(tex98, d4MatTexTransform(D4_MATTEX_GRADIENT_NOISE, uvC)).x) * 0.6;
        float3 gradient = d4Sample(tex90, float2(g2, g2)).xyz;
        float upper = saturate(exp2(log2((1.0 - fres) + height * 0.3) * 3.0) * 0.2);
        float lit = max(upper, exp2(log2(nl) * 0.9) * fres);
        float glow = clamp(saturate(upper * exp2(log2(nl) * 0.4)), 0.0, 1.0);

        GoblinTreasure x;
        x.color = saturate(lit) * (metalMix - gradient) + gradient;
        x.mask = lerp(glow * 19.9 + 0.1, glow * 7.9 + 0.1, mat(UseBaseGoblinColor));
        x.metal = metalMap;
        float wetRough, blood;
        D4ActorSurface s = goblinFinish(i, w, nv, x, tex159, i.texcoord15().xy, i.texcoord16().zw, i.texcoord13().xy, wetRough, blood);
        s.roughness = wetRough * lerp(d4Sample(roughness, w.uv0.xy).x, 0.100000001, blood);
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
    float t = saturate(max(mat(TranslucencyIntensity), mat(TranslucencyMinimumBrightness))) *
              (d4Sample(tex86, uvMask).x * 0.75 + 0.25);
    return mat(TranslucencyColorHero).xyz * t;
}

public struct GoblinObolTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i) { return goblinJellyTranslucency(i.texcoord13().zw); }
    public static bool on(D4Interpolants i) { return true; }
};

/// The jelly goblins' finish: blood on the colour, the hit flash, the vertex colour,
/// wetness, a grey coat, darker once dead, the highlight, then the override colour on the
/// rim; @p hv is the normal the hit flash's fresnel takes, @p emission the emission before
/// blood dims it. The coat roughens and unmetals too; no dither, the alpha 0.95.
D4ActorSurface goblinJellyFinish(D4Interpolants i, GoblinView w, float3 hv, float3 nv, float3 color, float emission,
                                 float metalMap, float coat, float2 uvAo)
{
    float3 hn = float3(hv.z * w.g.x + hv.x * w.g.z, hv.z * w.g.y + hv.y * w.g.z, hv.z * w.g.z);
    float3 flashN = (normalize(hn) - w.g) * mat(HitFlashNormalMapInfluence) + w.g;
    float flash = saturate(exp2(log2(abs(dot(w.vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

    float blood = d4ActorBlood(tex159, w.obj, mat(BloodinessBias), mat(BloodColor).w);
    float4 hf = d4HitFlash();
    float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
    float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
    float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
    float metalness = metalMap - metalMap * blood;
    float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(w.obj));
    float4 over = d4ActorOverrideColor();

    color = lerp(color, mat(BloodColor).xyz, blood);
    float flashMix = saturate(flashBoosted);
    float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
    float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
    float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
    float proximity = d4HitProximity(w.p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
    color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;
    color = mat(UseVertexColor) > 0.5 ? color * ((i.color0().xyz - 1.0) * mat(VertexColorInfluence) + 1.0) : color;
    float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
    color = lerp(color * wetDarken, float3(0.267358, 0.363604, 0.38891), coat);
    float3 highlight = d4HighlightColor() * exp2(log2(1.0 - w.nDotV) * mat(ChrHighlightFresnelPower));
    float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
    float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4DeathDarkenHeld() * 10000.0)));

    D4ActorSurface s;
    s.albedo = lerp(mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death)), over.xyz, over.w * glow);
    float wetRough = wet * (metalness * 0.084000014 - 0.28000003) + 1.0;
    s.roughness = lerp(lerp(d4Sample(roughness, w.uv0.xy).x, 0.100000001, blood) * wetRough, 0.800000012, coat);
    float metal = saturate(metalness * 1.20000005);
    s.metal = metal - metal * coat;
    s.ao = d4Sample(ao, uvAo).x * mat(AOMultiplier);
    s.viewNormal = nv;
    s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                     emission * (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) + proximity * flashBoosted) /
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

GoblinCrust goblinCrust(D4Interpolants i, GoblinView w, float2 n2x, float2 nb, float zb, float ao)
{
    float vc = i.texcoord10().z;
    float edge = exp2(log2(saturate((saturate(vc) - 0.349999994) * 2.0)) * 5.0);
    float cavity = saturate(1.0 - exp2(log2(ao) * 15.0));
    float low = saturate((vc - 0.100000001) * 2.0);
    float speck = low * d4Sample(tex46, w.obj.xy * 1.25).x;
    float crust = d4Sample(tex46, w.obj.xy * 2.5).x * saturate(cavity * edge + edge) + (low * 0.699999988) * (speck * speck);
    float top = saturate(exp2(log2(d4BoundsAt(w.obj, 2) * 1.25) * 10.0));
    float scroll = d4FrostScroll();
    float flake = d4Sample(tex46, float2(mad(w.uv0.x, 2.0, scroll), mad(w.uv0.y, 2.0, scroll))).x;

    GoblinCrust c;
    c.coat = d4ActorSurfaceState().y * saturate((flake * crust) * top);
    float4 d = d4Sample(tex49, w.obj.xy * 3.0);
    float2 nd = d.xy * 2.0 - 1.0;
    float zd = sqrt(max(1.0 - nd.x * nd.x - nd.y * nd.y, 0.0));
    c.n = float3(c.coat * ((0.800000012 - n2x.x) + d.x * 0.400000006) + nb.x,
                 c.coat * ((0.800000012 - n2x.y) + d.y * 0.400000006) + nb.y,
                 c.coat * ((1.0 - zb) + (zd - 1.0) * 0.200000003) + zb);
    return c;
}

/// `treasure_goblin_obol`: a ramp (tex89) read by two distorted, bump-offset noises (tex100,
/// tex99) and a fresnel, as albedo and emissive mask, under the crust; translucent.
public struct GoblinObol : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        GoblinView w = goblinView(i);
        float2 cyl = float2(d4BoundsAngle(w.obj), 1.0 - d4BoundsAt(w.obj, 2));
        bool own = mat(FlowGemUVMethod) == 1.0;
        float2 dd = d4SampleWith(tex105, uvNoiseSampler,
                                 d4MatTexTransform(D4_MATTEX_GOBLIN_DISTORTION, own ? i.texcoord14().zw : cyl)).xy * 2.0 - 1.0;
        float2 lean = float2((mat(UVDistortion1UStrength) * dd.x) * mat(UVDistortionGlobalStrength),
                             (mat(UVDistortion1VStrength) * dd.y) * mat(UVDistortionGlobalStrength));
        float3 tv = goblinTangentView(w);
        float rs = rsqrt(dot(tv, tv));
        float h5 = mat(BumpHeight) - 0.5;
        float o1 = h5 * mat(Noise1BumpOffset), o2 = mat(Noise2BumpOffset) * h5;
        float2 uv1 = own ? i.texcoord13().xy : cyl;
        float4 r0 = gMatTex[D4_MATTEX_GOBLIN_NOISE1], r1 = gMatTex[D4_MATTEX_GOBLIN_NOISE1 + 1];
        float2 uvN1 = float2(((r0.w + mat(UVDistortionNoise4Strength) * lean.x) + mad(r0.y, uv1.y, r0.x * uv1.x)) + (o1 * tv.x) * rs,
                             ((r1.w + mat(UVDistortionNoise4Strength) * lean.y) + mad(r1.y, uv1.y, r1.x * uv1.x)) - (o1 * tv.y) * rs);
        float2 uvT = d4MatTexTransform(D4_MATTEX_GOBLIN_NOISE2, own ? i.texcoord12().xy : cyl);
        float2 uvN2 = float2((uvT.x + mat(UVDistortionNoise3Strength) * lean.x) + (o2 * tv.x) * rs,
                             (uvT.y + mat(UVDistortionNoise3Strength) * lean.y) - (o2 * tv.y) * rs);
        float noise = saturate(mat(AlphaNoiseMultiplier) * (d4SampleWith(tex99, uvNoiseSampler, uvN2).x +
                                                             d4SampleWith(tex100, uvNoiseSampler, uvN1).x));
        float fresColor = saturate(saturate(exp2(log2(1.0 - w.nDotV) * mat(FresnelPowerColor)) * mat(FresnelSlopeColor)) +
                                   mat(FresnelBias));
        float rampAt = noise + fresColor;
        float3 ramp = d4SampleWith(tex89, rampSampler, float2(rampAt, rampAt)).xyz;

        float4 nm = d4Sample(normal, i.texcoord12().zw);
        float2 n2x = nm.xy * 2.0;
        float2 nb = n2x - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bv = mul(float3(nb, zb), w.tbn);
        GoblinCrust c = goblinCrust(i, w, n2x, nb, zb, d4Sample(ao, i.texcoord11().zw).x);
        float3 nv = mul(c.n, w.tbn);

        // The emissive map by its fresnel, and the emissive colour.
        float mask = mat(Emissive) * saturate(rampAt);
        float emFresnel = d4ActorFresnel(w.nDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, i.texcoord14().xy).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? cyl : i.texcoord15().xy;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        return goblinJellyFinish(i, w, bv, nv, lerp(ramp, emColor, mat(EmissiveColorLerp) * mask + emMap),
                                 (mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier),
                                 d4Sample(metal, i.texcoord11().xy).x, c.coat, i.texcoord11().zw);
    }
};

public struct GoblinGelatinousTranslucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i) { return goblinJellyTranslucency(i.texcoord14().xy); }
    public static bool on(D4Interpolants i) { return true; }
};

/// `treasure_goblin_gelatinous`: a ramp (tex89) read by two distorted, bump-offset noises
/// (tex100, tex99) off the fresnel and a fresnel of the normal, plus the albedo's colour
/// turned to a hue, under the crust; the ramp's place is the emissive mask; translucent.
public struct GoblinGelatinous : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        GoblinView w = goblinView(i);
        float2 cyl = float2(d4BoundsAngle(w.obj), 1.0 - d4BoundsAt(w.obj, 2));
        bool own = mat(FlowGemUVMethod) == 1.0;
        float2 dd = d4SampleWith(tex105, uvNoiseSampler,
                                 d4MatTexTransform(D4_MATTEX_GOBLIN_DISTORTION, own ? i.texcoord14().zw : cyl)).xy * 2.0 - 1.0;
        float2 lean = float2((mat(UVDistortion1UStrength) * dd.x) * mat(UVDistortionGlobalStrength),
                             (mat(UVDistortion1VStrength) * dd.y) * mat(UVDistortionGlobalStrength));
        float3 tv = goblinTangentView(w);
        float rs = rsqrt(dot(tv, tv));
        float h5 = mat(BumpHeight) - 0.5;
        float o1 = h5 * mat(Noise1BumpOffset), o2 = mat(Noise2BumpOffset) * h5;
        float2 uv1 = own ? i.texcoord13().zw : cyl, uv2 = own ? i.texcoord12().zw : cyl;
        float2 uvN1 = float2((uv1.x + mat(UVDistortionNoise4Strength) * lean.x) + (o1 * tv.x) * rs,
                             (uv1.y + mat(UVDistortionNoise4Strength) * lean.y) - (o1 * tv.y) * rs);
        float2 uvN2 = float2((uv2.x + mat(UVDistortionNoise3Strength) * lean.x) + (o2 * tv.x) * rs,
                             (uv2.y + mat(UVDistortionNoise3Strength) * lean.y) - (o2 * tv.y) * rs);
        float noise = saturate(mat(AlphaNoiseMultiplier) * (d4SampleWith(tex99, uvNoiseSampler, uvN2).x +
                                                             d4SampleWith(tex100, uvNoiseSampler, uvN1).x));
        float fresColor = saturate(exp2(log2(1.0 - w.nDotV) * mat(FresnelPowerColor)) * mat(FresnelSlopeColor));

        float4 nm = d4Sample(normal, i.texcoord13().xy);
        float2 n2x = nm.xy * 2.0;
        float2 nb = n2x - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bv = mul(float3(nb, zb), w.tbn);
        float3 fn = (w.g - bv) * mat(FresnelVertexNormalInfluence) + bv;
        float fres = d4ActorFresnel(dot(w.v, normalize(fn)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));
        float rampAt = saturate((noise - noise * fresColor) * 1.25) + fres;
        float3 ramp = d4SampleWith(tex89, rampSampler, float2(rampAt, rampAt)).xyz;

        // The albedo's saturation and peak, at the material's hue.
        float3 alb = d4Sample(albedo, i.texcoord11().zw).xyz;
        bool yz = alb.y < alb.z;
        float hi = yz ? alb.z : alb.y, lo = yz ? alb.y : alb.z;
        bool xh = alb.x < hi;
        float peak = xh ? hi : alb.x;
        float least = min(xh ? alb.x : hi, lo);
        float3 tint = d4HsvToRgb(float3(mat(HSVHueShift), ((peak - least) / (peak + 1.1920929e-07)) * 0.050000012 + 0.75, peak * 0.5));

        GoblinCrust c = goblinCrust(i, w, n2x, nb, zb, d4Sample(ao, i.texcoord12().xy).x);
        float3 nv = mul(c.n, w.tbn);
        return goblinJellyFinish(i, w, bv, nv, ramp + tint, mat(Emissive) * rampAt, d4Sample(metal, i.texcoord11().xy).x,
                                 c.coat, i.texcoord12().xy);
    }
};
