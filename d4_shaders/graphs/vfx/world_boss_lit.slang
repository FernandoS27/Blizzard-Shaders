// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The world boss's lit spawn pieces (V5 round 3, fork H), each a front of the dimmed lit
// transparent surface (graphs/vfx/actor_transparent.slang, VfxLitDimmed), its glow the emission.
// Both are goo the mesh's v fades in, a distortion moving their maps; two colour maps, a grey
// toward the lip and a rim colour make the colour, which takes the uber's recolour, the hostile
// tint and Helltide's water; the alpha is the forward uber's.
// `worldBoss_abyssLord_spawnCrack_goo`: its normal map, eased in from a leaning rest by its mask;
// the view reflected off the map near that rest reads a glint; the fresnel's rim.
// `worldBoss_abyssLord_spawnPool_blackunder`: a normal map over a detail one; half metal, fully
// rough out of the water. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_transparent";
__include "graphs/vfx/world_boss_pool";

/// Where the crack's vertex program leaves its UVs: the mesh's first on TEXCOORD7, ten pairs
/// from TEXCOORD8.
public struct VfxSpawnCrackUvs
{
    [ForceInline] public static float meshV(Interpolants i) { return i.texcoord7().y; }
    [ForceInline] public static float2 normal(Interpolants i) { return vfxPackedPair(i, 8, 0); }
    [ForceInline] public static float2 roughness(Interpolants i) { return vfxPackedPair(i, 8, 1); }
    [ForceInline] public static float2 metal(Interpolants i) { return vfxPackedPair(i, 8, 2); }
    [ForceInline] public static float2 emissive(Interpolants i) { return vfxPackedPair(i, 8, 3); }
    [ForceInline] public static float2 distortion(Interpolants i) { return vfxPackedPair(i, 8, 4); }
    [ForceInline] public static float2 dissolve(Interpolants i) { return vfxPackedPair(i, 8, 5); }
    [ForceInline] public static float2 color(Interpolants i) { return vfxPackedPair(i, 8, 6); }
    [ForceInline] public static float2 noise(Interpolants i) { return vfxPackedPair(i, 8, 7); }
    [ForceInline] public static float2 layer(Interpolants i) { return vfxPackedPair(i, 8, 8); }
    [ForceInline] public static float2 mask(Interpolants i) { return vfxPackedPair(i, 8, 9); }
};

/// How far the distortion throws the colour maps and, ten times less, the normal and noise
/// maps; each centred. The narrow pair is the game's rounding, not the nearest float.
static const float kCrackThrowWide = 0.2;
static const float kCrackThrowWideOffset = -0.1;
static const float kCrackThrowNarrow = asfloat(0x3CA3D70Bu); // formula: 0.02, as the game rounds it
static const float kCrackThrowNarrowOffset = asfloat(0xBC23D70Bu); // formula: -0.01, as the game rounds it
/// The rest the normal leans from (x and y; z 1). The light's normal leaves it by the mask; the
/// reflection reads the map 0.05 of the way from it. The game folded the map's unpacking in.
static const float kCrackRest = 0.21952;
static const float kCrackRestShift = -1.21952; // formula: -1 - kCrackRest
static const float kCrackReflectScale = 0.1; // formula: 0.05 of the unpacked map's 2
static const float kCrackReflectRest = 0.158544; // formula: 0.95 * kCrackRest - 0.05
static const float kCrackReflectZ = 0.05;
/// The noise's gain on the glint and the alpha, and how fast the mesh's v fades the goo in.
static const float kCrackNoiseGain = 1.25;
static const float kCrackFadeIn = 5.0;
/// The grey the colour turns to toward the lip: its luma by 4, by (v + 0.15) to the 10th.
static const float kCrackGreyGain = 4.0;
static const float kCrackGreyBias = 0.15;
static const float kCrackGreyPower = 10.0;
/// The lip's light, v to the 3.5th: by 0.075 into the colour, by 0.1 into the glow.
static const float kCrackLipPower = 3.5;
static const float kCrackLipColor = 0.075;
static const float kCrackLipGlow = 0.1;
/// The rim's colour, by the fresnel and Emissive.
static const float3 kCrackRimColor = float3(0.113921, 0.157281, 0.035614);
/// What Helltide's water keeps of the sea's colour where the goo is.
static const float kCrackWaterKeep = 0.6;

/// The spawn crack's surface (VfxActorTransparent's front).
public struct VfxLitFrontSpawnCrack : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float3 V = normalize(-i.viewPosition());
        // The distortion shares the probes' sampler.
        float2 thrown = sampleMapWith(vfx::distortionMap1, passSampler3, VfxSpawnCrackUvs.distortion(i)).xy;
        float2 wide = thrown * kCrackThrowWide + kCrackThrowWideOffset;
        float2 narrow = thrown * kCrackThrowNarrow + kCrackThrowNarrowOffset;

        float2 texel = sampleMap(vfx::normalMap, narrow + VfxSpawnCrackUvs.normal(i)).xy;
        float bump = unpackNormal(texel).z - 1.0;
        float3 reflectN = float3(texel.x * kCrackReflectScale + kCrackReflectRest,
                                 texel.y * kCrackReflectScale + kCrackReflectRest, bump * kCrackReflectZ + 1.0);
        float2 glintUv = V.xy - (dot(V, reflectN) * 2.0) * reflectN.xy;
        float mask = sampleMap(vfx::crackMaskMap, VfxSpawnCrackUvs.mask(i)).x;
        float noise = sampleMap(vfx::alphaNoiseMap1, narrow + VfxSpawnCrackUvs.noise(i)).x;
        float lift = mask * bump;
        float3 leaned = float3((texel.x * 2.0 + kCrackRestShift) * mask + kCrackRest,
                               (texel.y * 2.0 + kCrackRestShift) * mask + kCrackRest, lift + 1.0);
        float3 layer = sampleMap(vfx::spawnPoolMap, wide + VfxSpawnCrackUvs.layer(i)).xyz;
        float3 tint = sampleMap(vfx::colorMap, wide + VfxSpawnCrackUvs.color(i)).xyz;
        float noisy = saturate(noise * kCrackNoiseGain);
        float glint = sampleMap(vfx::crackGlintMap, glintUv).x * noisy;

        // The rim: the game normalizes the unit view once more.
        float facing = dot(normalize(V), normalize(tangentToView(leaned, i)));
        float twoSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
        float rim = saturate(powExp2((1.0 - facing) - (abs(facing) - facing) * twoSided, mat(FresnelPowerColor)) *
                             mat(FresnelSlopeColor));
        rim = invertBy(rim, saturate(ceil(mat(FresnelInverseColor))));

        float3 masked = (glint + (layer * 2.0) * tint) * mask;
        float grey = dot(masked, kRec709Luma) * kCrackGreyGain;
        float greying = saturate(powExp2(VfxSpawnCrackUvs.meshV(i) + kCrackGreyBias, kCrackGreyPower));
        float lip = powExp2(VfxSpawnCrackUvs.meshV(i), kCrackLipPower);
        float3 color = (((grey - masked) * greying + masked) + saturate(lip * kCrackLipColor)) +
                       (rim * kCrackRimColor) * mat(Emissive);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float dissolved = saturate((mat(AlphaDissolve) * 2.0 - 1.0) +
                                   sampleMap(vfx::crackDissolveMap, VfxSpawnCrackUvs.dissolve(i)).x);
        float shaped = (saturate(VfxSpawnCrackUvs.meshV(i) * kCrackFadeIn) * noisy) * dissolved;
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float exposure = viewExposure();
        float glow = ((mat(Emissive) * rim + glint) + sampleMap(emissiveMaskMap, VfxSpawnCrackUvs.emissive(i)).x) +
                     saturate(lip) * kCrackLipGlow;
        float glowExposed = mat(EmissiveMultiplier) * glow;
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);

        float wet = vfxWet();
        bool water = matOn(RecolorForHelltideWater);
        float3 tinted = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();
        float3 bumped = float3(mat(NormalIntensity) * leaned.x, mat(NormalIntensity) * leaned.y,
                               mat(NormalIntensity) * lift + 1.0);
        VfxLitSurface s;
        s.albedo = saturate(water ? ((sea - tinted) + (sea * kCrackWaterKeep - sea) * shaped) * wet + tinted : tinted);
        s.normal = tangentToView(rsqrt(dot(bumped, bumped)) * bumped, i);
        s.roughness = saturate(water ? wet * (vfx::kWaterRoughness - shaped) + shaped :
                                       sampleMap(vfx::roughnessMap, VfxSpawnCrackUvs.roughness(i)).x * mask);
        s.metal = saturate(sampleMap(vfx::metalMap, VfxSpawnCrackUvs.metal(i)).x);
        s.ao = 1.0;
        s.emission = s.albedo * emission;
        s.alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return s;
    }
};

/// Where the black under's vertex program leaves its UVs: the mesh's first on TEXCOORD7, six
/// pairs from TEXCOORD8.
public struct VfxSpawnPoolUnderUvs
{
    [ForceInline] public static float meshV(Interpolants i) { return i.texcoord7().y; }
    [ForceInline] public static float2 normal(Interpolants i) { return vfxPackedPair(i, 8, 0); }
    [ForceInline] public static float2 detail(Interpolants i) { return vfxPackedPair(i, 8, 1); }
    [ForceInline] public static float2 distortion(Interpolants i) { return vfxPackedPair(i, 8, 2); }
    [ForceInline] public static float2 color(Interpolants i) { return vfxPackedPair(i, 8, 3); }
    [ForceInline] public static float2 dissolve(Interpolants i) { return vfxPackedPair(i, 8, 4); }
    [ForceInline] public static float2 layer(Interpolants i) { return vfxPackedPair(i, 8, 5); }
};

/// The black under's colour: brightened (by 4, saturated) by (v + 0.15) cubed, toward its grey
/// (luma by 4) by (v + 0.25) to the 5th, lit at the lip by v to the 1.5th by a quarter; its alpha
/// faded in three times as fast as the colour; its glow the colour's luma and 0.1; its metal.
static const float kPoolUnderBright = 4.0;
static const float kPoolUnderBrightPower = 3.0;
static const float kPoolUnderGreyBias = 0.25;
static const float kPoolUnderGreyPower = 5.0;
static const float kPoolUnderLipPower = 1.5;
static const float kPoolUnderLip = 0.25;
static const float kPoolUnderAlphaFade = 3.0;
static const float kPoolUnderGlow = 0.1;
static const float kPoolUnderMetal = 0.5;

/// The spawn pool's black under's surface (VfxActorTransparent's front).
public struct VfxLitFrontSpawnPoolUnder : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        // The distortion shares the probes' sampler.
        float2 warp = sampleMapWith(vfx::distortionMap1, passSampler3, VfxSpawnPoolUnderUvs.distortion(i)).xy *
                      kSpawnPoolThrow + kSpawnPoolThrowOffset;
        float3 layer = sampleMap(vfx::spawnPoolMap, warp + VfxSpawnPoolUnderUvs.layer(i)).xyz;
        float3 tint = sampleMap(vfx::colorMap, warp + VfxSpawnPoolUnderUvs.color(i)).xyz;
        float v = VfxSpawnPoolUnderUvs.meshV(i);
        float fadeIn = saturate(v * kCrackFadeIn);
        float3 base = ((layer * 2.0) * tint) * fadeIn;
        float bright = saturate(powExp2(v + kCrackGreyBias, kPoolUnderBrightPower));
        float3 brightened = (saturate(base * kPoolUnderBright) - base) * bright + base;
        float grey = dot(brightened, kRec709Luma) * kCrackGreyGain;
        float greying = saturate(powExp2(v + kPoolUnderGreyBias, kPoolUnderGreyPower));
        float3 lipped = ((grey - brightened) * greying + brightened) +
                        saturate(powExp2(v, kPoolUnderLipPower)) * kPoolUnderLip;
        float3 color = (mat(Emissive) * kCrackRimColor) * (lipped + mat(EmissiveAddMultiplier));
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float dissolved = saturate((mat(AlphaDissolve) * 2.0 - 1.0) +
                                   sampleMap(vfx::crackDissolveMap, VfxSpawnPoolUnderUvs.dissolve(i)).x);
        float shaped = saturate(fadeIn * kPoolUnderAlphaFade) * dissolved;
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float exposure = viewExposure();
        float glow = (dot(lipped, kRec709Luma) + kPoolUnderGlow) * mat(Emissive) + mat(EmissiveAddMultiplier);
        float glowExposed = mat(EmissiveMultiplier) * glow;
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);

        // The normal map over the detail map, at Normal Intensity.
        float3 under = unpackNormal(sampleMap(vfx::detailNormalMap, VfxSpawnPoolUnderUvs.detail(i)).xy);
        float3 over = unpackNormal(sampleMap(vfx::normalMap, VfxSpawnPoolUnderUvs.normal(i)).xy);
        float3 laid = float3(over.x * under.z + over.z * under.x, over.y * under.z + over.z * under.y, over.z * under.z);
        float unit = rsqrt(dot(laid, laid));
        float3 bumped = float3((mat(NormalIntensity) * laid.x) * unit, (mat(NormalIntensity) * laid.y) * unit,
                               (unit * laid.z - 1.0) * mat(NormalIntensity) + 1.0);

        float wet = vfxWet();
        bool water = matOn(RecolorForHelltideWater);
        float3 tinted = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();
        VfxLitSurface s;
        s.albedo = saturate(water ? ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * wet + tinted : tinted);
        s.normal = tangentToView(rsqrt(dot(bumped, bumped)) * bumped, i);
        s.roughness = saturate(water ? wet * (vfx::kWaterRoughness - shaped) + shaped : 1.0);
        s.metal = kPoolUnderMetal;
        s.ao = 1.0;
        s.emission = s.albedo * emission;
        s.alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return s;
    }
};
