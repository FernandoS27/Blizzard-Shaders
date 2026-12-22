// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The actor graphs' names for the texture slots whose meaning is the graph's own: one
// name per meaning, so a slot read as two things has two names here. slangc emits the
// slot itself for each, so the program does not change.

#include "prelude.slangh"

namespace diablo4::actor
{
/// The colour noise's distortion.
public property Texture2D<float4> colorNoiseDistortionMap { get { return tex10; } }

/// Slot 11: the emissive colour map, or a colour tint, a flowing colour, the translucency's colour, an
/// iridescence ramp, a variant's albedo, a goblin bag's colour or a gem's gradient.
public property Texture2D<float4> bagColorMap { get { return tex11; } }
public property Texture2D<float4> colorTintMap { get { return tex11; } }
public property Texture2D<float4> emissiveColorMap { get { return tex11; } }
public property Texture2D<float4> flowColorMap { get { return tex11; } }
public property Texture2D<float4> gemGradientMap { get { return tex11; } }
public property Texture2D<float4> iridescenceRampMap { get { return tex11; } }
public property Texture2D<float4> translucencyColorMap { get { return tex11; } }
public property Texture2D<float4> variantAlbedoMap { get { return tex11; } }

/// Slot 12: the butcher's blood streaks, the sea hag's death wipe, or the cinematics' procedural blood's noise.
public property Texture2D<float4> bloodFlowNoiseMap { get { return tex12; } }
public property Texture2D<float4> bloodStreakMap { get { return tex12; } }
public property Texture2D<float4> deathWipeMap { get { return tex12; } }

/// Slot 13: a second albedo or emissive colour, the hair's or the hollow's colour, or a graph's own colour map
/// (sand grains, lava, a goblin bag's pattern, a matcap, constellations).
public property Texture2D<float4> albedo2Map { get { return tex13; } }
public property Texture2D<float4> bagPatternMap { get { return tex13; } }
public property Texture2D<float4> constellationMap { get { return tex13; } }
public property Texture2D<float4> emissiveColor2Map { get { return tex13; } }
public property Texture2D<float4> hairEmissiveColorMap { get { return tex13; } }
public property Texture2D<float4> hollowAlbedoMap { get { return tex13; } }
public property Texture2D<float4> lavaOverlayColorMap { get { return tex13; } }
public property Texture2D<float4> matcapMap { get { return tex13; } }
public property Texture2D<float4> sandGrainMap { get { return tex13; } }

/// Slot 14: the random ramp's opacity.
public property Texture2D<float4> rampOpacityMap { get { return tex14; } }

/// Slot 15: the blood's colour, or a portal's ramp, a rock's or the lava's albedo.
public property Texture2D<float4> bloodColorMap { get { return tex15; } }
public property Texture2D<float4> lavaAlbedoMap { get { return tex15; } }
public property Texture2D<float4> portalRampMap { get { return tex15; } }
public property Texture2D<float4> rockAlbedoMap { get { return tex15; } }

/// Slot 16: the cinematics' scalar map, or the random ramp's opacity mask.
public property Texture2D<float4> rampOpacityMaskMap { get { return tex16; } }
public property Texture2D<float4> scalarMap { get { return tex16; } }

/// Slot 19: the strands' opacity, or an opacity noise, the random ramp's or the pulse's noise.
public property Texture2D<float4> hairOpacityMap { get { return tex19; } }
public property Texture2D<float4> opacityNoiseMap { get { return tex19; } }
public property Texture2D<float4> pulseNoiseMap { get { return tex19; } }
public property Texture2D<float4> rampOpacityNoiseMap { get { return tex19; } }

/// Slot 42: a second emissive mask.
public property Texture2D<float4> emissiveMask2Map { get { return tex42; } }

/// Slot 43: a noise colour, bubbles, or the texture lerp's first layer.
public property Texture2D<float4> bubbleMap { get { return tex43; } }
public property Texture2D<float4> lerpLayer1Map { get { return tex43; } }
public property Texture2D<float4> noiseColorMap { get { return tex43; } }

/// Slot 45: a second noise colour, bubbles' sparkle, a normal mask, a scalar noise, fire, or the texture
/// lerp's second layer.
public property Texture2D<float4> bubbleSparkleMap { get { return tex45; } }
public property Texture2D<float4> fireMap { get { return tex45; } }
public property Texture2D<float4> lerpLayer2Map { get { return tex45; } }
public property Texture2D<float4> noiseColor2Map { get { return tex45; } }
public property Texture2D<float4> normalMaskMap { get { return tex45; } }
public property Texture2D<float4> scalarNoise1Map { get { return tex45; } }

/// Slot 46: the frost's noise, or a dissolve's map, or a goblin's glint.
public property Texture2D<float4> dissolveMap { get { return tex46; } }
public property Texture2D<float4> frostNoiseMap { get { return tex46; } }
public property Texture2D<float4> glintMap { get { return tex46; } }

/// Slot 47: an inner or a leaf's normal.
public property Texture2D<float4> innerNormalMap { get { return tex47; } }
public property Texture2D<float4> leafNormalMap { get { return tex47; } }

/// Slot 48: the hollow's normal, or a second normal, a liquid's, sand's, a shell's, the lava overlay's, a
/// variant's or a gem's normal, a dither or a detail map.
public property Texture2D<float4> detail1Map { get { return tex48; } }
public property Texture2D<float4> ditherMap { get { return tex48; } }
public property Texture2D<float4> gemNormalMap { get { return tex48; } }
public property Texture2D<float4> hollowNormalMap { get { return tex48; } }
public property Texture2D<float4> lavaOverlayNormalMap { get { return tex48; } }
public property Texture2D<float4> liquidNormalMap { get { return tex48; } }
public property Texture2D<float4> normal2Map { get { return tex48; } }
public property Texture2D<float4> sandNormalMap { get { return tex48; } }
public property Texture2D<float4> shellNormalMap { get { return tex48; } }
public property Texture2D<float4> variantNormalMap { get { return tex48; } }

/// Slot 49: a crystal's normal, or the frost's ice, a rock's, the lava's, a masked or a layer's normal, or a
/// detail map.
public property Texture2D<float4> crystalNormalMap { get { return tex49; } }
public property Texture2D<float4> detail2Map { get { return tex49; } }
public property Texture2D<float4> frostIceMap { get { return tex49; } }
public property Texture2D<float4> lavaNormalMap { get { return tex49; } }
public property Texture2D<float4> layerNormal2Map { get { return tex49; } }
public property Texture2D<float4> maskedNormalMap { get { return tex49; } }
public property Texture2D<float4> rockNormalMap { get { return tex49; } }

/// Slot 50: the water's normal, or a wound's, a rock's or a spawn's normal.
public property Texture2D<float4> rockNormal2Map { get { return tex50; } }
public property Texture2D<float4> upNormalMap { get { return tex50; } }
public property Texture2D<float4> waterNormalMap { get { return tex50; } }
public property Texture2D<float4> woundNormalMap { get { return tex50; } }

/// Slot 51: the blood's normal, or the colour noise's or the vein's.
public property Texture2D<float4> bloodNormalMap { get { return tex51; } }
public property Texture2D<float4> noiseNormalMap { get { return tex51; } }
public property Texture2D<float4> veinNormalMap { get { return tex51; } }

/// Slot 52: a layer's or an overlay's normal, a spawn's, the cinematics' blood normal, or a detail map.
public property Texture2D<float4> detailMap { get { return tex52; } }
public property Texture2D<float4> downNormalMap { get { return tex52; } }
public property Texture2D<float4> layerNormal1Map { get { return tex52; } }
public property Texture2D<float4> layerNormalMap { get { return tex52; } }
public property Texture2D<float4> overlayNormalMap { get { return tex52; } }
public property Texture2D<float4> pbrBloodNormalMap { get { return tex52; } }

/// Slot 87: the opacity, or an erosion, the sky's mask or a height.
public property Texture2D<float4> erodeMap { get { return tex87; } }
public property Texture2D<float4> heightMap { get { return tex87; } }
public property Texture2D<float4> opacityMap { get { return tex87; } }
public property Texture2D<float4> skyMaskMap { get { return tex87; } }


/// The colour ramp.
public property Texture2D<float4> colorRampMap { get { return tex89; } }

/// Slot 90: the vein's glow ramp, a sheen's gradient or the VFX layer's map.
public property Texture2D<float4> sheenGradientMap { get { return tex90; } }
public property Texture2D<float4> veinGlowRampMap { get { return tex90; } }
public property Texture2D<float4> vfxLayerMap { get { return tex90; } }

/// The malignant tube's gradient.
public property Texture2D<float4> tubeGradientMap { get { return tex92; } }

/// Slot 93: a gem's mask, or a hero's colour sets' mask, a noise's, an overlay's or a colour's mask, a
/// gradient's row or the VFX layer's shape.
public property Texture2D<float4> colorMaskMap { get { return tex93; } }
public property Texture2D<float4> gemMaskMap { get { return tex93; } }
public property Texture2D<float4> gradientRowMap { get { return tex93; } }
public property Texture2D<float4> hairDyeMaskMap { get { return tex93; } }
public property Texture2D<float4> noiseMaskMap { get { return tex93; } }
public property Texture2D<float4> overlayMaskMap { get { return tex93; } }
public property Texture2D<float4> vfxShapeMap { get { return tex93; } }

/// Slot 94: the dissolve's swipe, or the lightning.
public property Texture2D<float4> dissolveSwipeMap { get { return tex94; } }
public property Texture2D<float4> lightningMap { get { return tex94; } }

/// The hair's gradient from root to tip.
public property Texture2D<float4> hairGradientMap { get { return tex96; } }

/// Slot 97: a noise, the hair's or a dissolve's, an edge's, or the first alpha noise.
public property Texture2D<float4> alphaNoise1Map { get { return tex97; } }
public property Texture2D<float4> dissolveNoiseMap { get { return tex97; } }
public property Texture2D<float4> edgeNoiseMap { get { return tex97; } }
public property Texture2D<float4> hairNoiseMap { get { return tex97; } }
public property Texture2D<float4> noiseMap { get { return tex97; } }

/// Slot 98: a second noise, a wound's, an edge's or a gem's, the second alpha noise, the gradient's noise, a
/// parallax height or a bloat.
public property Texture2D<float4> alphaNoise2Map { get { return tex98; } }
public property Texture2D<float4> bloatMap { get { return tex98; } }
public property Texture2D<float4> edgeNoise2Map { get { return tex98; } }
public property Texture2D<float4> gemNoiseMap { get { return tex98; } }
public property Texture2D<float4> gradientNoiseMap { get { return tex98; } }
public property Texture2D<float4> noise2Map { get { return tex98; } }
public property Texture2D<float4> parallaxHeightMap { get { return tex98; } }
public property Texture2D<float4> woundNoiseMap { get { return tex98; } }

/// Slot 99: the colour noise, a layer's emission, an overdrive, a ruler's or a hologram's noise, a stone's
/// emission or the third alpha noise.
public property Texture2D<float4> alphaNoise3Map { get { return tex99; } }
public property Texture2D<float4> colorNoiseMap { get { return tex99; } }
public property Texture2D<float4> holoNoiseMap { get { return tex99; } }
public property Texture2D<float4> layerEmissiveMap { get { return tex99; } }
public property Texture2D<float4> overdriveMap { get { return tex99; } }
public property Texture2D<float4> rulerNoiseMap { get { return tex99; } }
public property Texture2D<float4> stoneEmissiveMap { get { return tex99; } }

/// Slot 100: the sky's noise, a background, or the fourth alpha noise.
public property Texture2D<float4> alphaNoise4Map { get { return tex100; } }
public property Texture2D<float4> backgroundMap { get { return tex100; } }
public property Texture2D<float4> skyNoiseMap { get { return tex100; } }

/// The mount's iridescence mask.
public property Texture2D<float4> mountIridescenceMaskMap { get { return tex103; } }

/// Slot 104: the translucency, or a skin's tint.
public property Texture2D<float4> skinTintMap { get { return tex104; } }
public property Texture2D<float4> translucencyMap { get { return tex104; } }

/// The UV distortion.
public property Texture2D<float4> distortionMap { get { return tex105; } }

/// Slot 106: the emissive maps' distortion, or a second distortion.
public property Texture2D<float4> distortion2Map { get { return tex106; } }
public property Texture2D<float4> emissiveDistortionMap { get { return tex106; } }

/// Slot 107: the blood's layers, or a water mask, a flow's strength, a wobble or a gradient.
public property Texture2D<float4> bloodLayerMap { get { return tex107; } }
public property Texture2D<float4> flowStrengthMap { get { return tex107; } }
public property Texture2D<float4> gradientMap { get { return tex107; } }
public property Texture2D<float4> waterMaskMap { get { return tex107; } }
public property Texture2D<float4> wobbleMap { get { return tex107; } }

/// Slot 108: the cloth's mask, or an iridescence's, the stars', a matcap's or a parallax's mask, the
/// cinematics' opacity, a growth or a variation.
public property Texture2D<float4> clothMaskMap { get { return tex108; } }
public property Texture2D<float4> growthMap { get { return tex108; } }
public property Texture2D<float4> igcOpacityMap { get { return tex108; } }
public property Texture2D<float4> iridescenceMaskMap { get { return tex108; } }
public property Texture2D<float4> matcapMaskMap { get { return tex108; } }
public property Texture2D<float4> parallaxMaskMap { get { return tex108; } }
public property Texture2D<float4> starMaskMap { get { return tex108; } }
public property Texture2D<float4> variationMap { get { return tex108; } }

/// A variant's roughness.
public property Texture2D<float4> variantRoughnessMap { get { return tex112; } }

/// Slot 113: the hollow's roughness, or a second roughness, the lava overlay's or a gem's.
public property Texture2D<float4> gemRoughnessMap { get { return tex113; } }
public property Texture2D<float4> hollowRoughnessMap { get { return tex113; } }
public property Texture2D<float4> lavaOverlayRoughnessMap { get { return tex113; } }
public property Texture2D<float4> roughness2Map { get { return tex113; } }

/// Slot 114: a rock's or the lava's roughness.
public property Texture2D<float4> lavaRoughnessMap { get { return tex114; } }
public property Texture2D<float4> rockRoughnessMap { get { return tex114; } }

/// Slot 115: a layer's or a rock's second roughness.
public property Texture2D<float4> layerRoughnessMap { get { return tex115; } }
public property Texture2D<float4> rockRoughness2Map { get { return tex115; } }

/// The hollow's metal.
public property Texture2D<float4> hollowMetalMap { get { return tex117; } }

/// Slot 118: a rock's metal, or the cinematics' translucency.
public property Texture2D<float4> igcTranslucencyMap { get { return tex118; } }
public property Texture2D<float4> rockMetalMap { get { return tex118; } }

/// A rock's second metal.
public property Texture2D<float4> rockMetal2Map { get { return tex119; } }

/// Slot 120: the skin's cavity, or a variant's AO.
public property Texture2D<float4> cavityMap { get { return tex120; } }
public property Texture2D<float4> variantAoMap { get { return tex120; } }

/// A second AO.
public property Texture2D<float4> ao2Map { get { return tex121; } }

/// Slot 122: a rock's AO, or the cinematics' veins.
public property Texture2D<float4> rockAoMap { get { return tex122; } }
public property Texture2D<float4> veinMap { get { return tex122; } }

/// A rock's second AO.
public property Texture2D<float4> rockAo2Map { get { return tex123; } }

/// Slot 159: the blood laid around the bounds, or the shapeshift's ramp, a stain, the ice's normal or a
/// goblin's swirl.
public property Texture2D<float4> bloodMap { get { return tex159; } }
public property Texture2D<float4> iceNormalMap { get { return tex159; } }
public property Texture2D<float4> shapeshiftRampMap { get { return tex159; } }
public property Texture2D<float4> stainMap { get { return tex159; } }
public property Texture2D<float4> swirlMap { get { return tex159; } }

/// Slot 160: the shapeshift's noise or the heroes' ramp, or the blood where 159 holds a stain or the ice.
public property Texture2D<float4> bloodMap2 { get { return tex160; } }
public property Texture2D<float4> heroShapeshiftRampMap { get { return tex160; } }
public property Texture2D<float4> shapeshiftNoiseMap { get { return tex160; } }

/// Slot 161: the hair's blood, or the heroes' shapeshift noise, or the ice's roughness.
public property Texture2D<float4> hairBloodMap { get { return tex161; } }
public property Texture2D<float4> heroShapeshiftNoiseMap { get { return tex161; } }
public property Texture2D<float4> iceRoughnessMap { get { return tex161; } }

/// The VFX layer's first noise.
public property Texture2D<float4> vfxNoise1Map { get { return tex197; } }

/// The VFX layer's second noise.
public property Texture2D<float4> vfxNoise2Map { get { return tex198; } }

/// Slot 201: the emissive map, or a tint's layer, the stars, a celestial layer or a variant's emission.
public property Texture2D<float4> celestialLayer1Map { get { return tex201; } }
public property Texture2D<float4> emissiveTextureMap { get { return tex201; } }
public property Texture2D<float4> starMap { get { return tex201; } }
public property Texture2D<float4> tintLayerMap { get { return tex201; } }
public property Texture2D<float4> variantEmissiveMap { get { return tex201; } }

/// Slot 202: a second emissive map, or the hollow's, a sparkle's mask, a bump, a tube's noise, a celestial
/// layer, a flow's mask or the lava overlay's emission.
public property Texture2D<float4> celestialLayer2Map { get { return tex202; } }
public property Texture2D<float4> emissive2Map { get { return tex202; } }
public property Texture2D<float4> flowMaskMap { get { return tex202; } }
public property Texture2D<float4> hollowEmissiveMap { get { return tex202; } }
public property Texture2D<float4> lavaOverlayEmissiveMap { get { return tex202; } }
public property Texture2D<float4> parallaxBumpMap { get { return tex202; } }
public property Texture2D<float4> shellBumpMap { get { return tex202; } }
public property Texture2D<float4> sparkleMaskMap { get { return tex202; } }
public property Texture2D<float4> tubeNoiseMap { get { return tex202; } }

/// Slot 203: a sparkle's noise, or a gem's sparkle, a celestial layer, the lava's emission, a pulse's mask or a
/// veil's noise.
public property Texture2D<float4> celestialLayer3Map { get { return tex203; } }
public property Texture2D<float4> gemSparkleMap { get { return tex203; } }
public property Texture2D<float4> lavaEmissiveMap { get { return tex203; } }
public property Texture2D<float4> pulseMaskMap { get { return tex203; } }
public property Texture2D<float4> sparkleNoiseMap { get { return tex203; } }
public property Texture2D<float4> veilNoiseMap { get { return tex203; } }

/// A veil's distortion.
public property Texture2D<float4> veilDistortionMap { get { return tex204; } }

/// The cinematics' second scalar noise.
public property Texture2D<float4> scalarNoise2Map { get { return tex216; } }

/// The cinematics' third scalar noise.
public property Texture2D<float4> scalarNoise3Map { get { return tex217; } }

/// Slot 221: the blood's mask, or the hollow's or the vein's.
public property Texture2D<float4> bloodMaskMap { get { return tex221; } }
public property Texture2D<float4> hollowMaskMap { get { return tex221; } }
public property Texture2D<float4> veinMaskMap { get { return tex221; } }

/// The skin's mask.
public property Texture2D<float4> skinMaskMap { get { return tex228; } }

/// The skin's art.
public property Texture2D<float4> skinArtMap { get { return tex230; } }

/// The ghosts' fade, one texel read at (0, 0) [inferred] (V5 round 3, fork C).
public property Texture2D<float4> ghostFadeMap { get { return tex159; } }

/// In the ghosts' colour pass the fade is slot 160's, slot 159 the dissolve's threshold, each one
/// texel read at (0, 0) [inferred].
public property Texture2D<float4> ghostColorFadeMap { get { return tex160; } }
public property Texture2D<float4> ghostDissolveMap { get { return tex159; } }

/// The cloud around `mount_ghost_armor`'s bounds: its noise, and the layer falling through it.
public property Texture2D<float4> ghostCloudMap { get { return tex99; } }
public property Texture2D<float4> ghostCloudFallMap { get { return tex100; } }

/// The noises wrapped around `npc_mirage`'s bounds (later passes, fork U) [inferred]: the one that
/// warps, the one that falls and cuts the sweep's edge, and the smoke that thins the body.
public property Texture2D<float4> mirageWarpMap { get { return tex16; } }
public property Texture2D<float4> mirageNoiseMap { get { return tex42; } }
public property Texture2D<float4> mirageSmokeMap { get { return tex44; } }
} // namespace diablo4::actor
