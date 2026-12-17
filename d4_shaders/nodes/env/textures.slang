// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The env graphs' names for the texture slots whose meaning changes from shader to
// shader: one alias per meaning, each the slot it reads. slangc emits the slot itself,
// so an alias changes no program.

#include "prelude.slangh"

namespace diablo4::env
{
// ---- Dissolves, gradients and noises

/// The dissolve's map, which with the direction sets where the surface stands.
public property Texture2D<float4> dissolveMap { get { return tex19; } }
/// The noise dissolve's own map.
public property Texture2D<float4> noiseDissolveMap { get { return tex12; } }
/// The tornado dissolve's own map.
public property Texture2D<float4> tornadoDissolveMap { get { return tex42; } }
/// A gradient read along a value (a dissolve's edge, an iridescence), by gradientSampler.
public property Texture2D<float4> gradientMap { get { return tex89; } }
/// The ramp a glow's colour is read from, along the glow.
public property Texture2D<float4> rampMap { get { return tex89; } }
/// A scrolling noise read twice (the pulse's, the noise glows').
public property Texture2D<float4> noiseMap { get { return tex19; } }
/// The blue-noise scenes' second alpha.
public property Texture2D<float4> secondAlphaMap { get { return tex19; } }
/// The vtex scenes' height, which the virtual texture must clear.
public property Texture2D<float4> heightMap { get { return tex19; } }
/// The chargeable props' reveal gradient.
public property Texture2D<float4> revealMap { get { return tex19; } }
/// The tornado's burn.
public property Texture2D<float4> burnMap { get { return tex19; } }
/// The tornado's and noise glows' emissive mask.
public property Texture2D<float4> emissiveMask2Map { get { return tex12; } }
/// A layer's normal map (the tornado's blended one).
public property Texture2D<float4> layerNormalMap { get { return tex47; } }

// ---- Props

/// The anisotropic props' strength.
public property Texture2D<float4> anisotropyMap { get { return tex108; } }
/// The scale props' alpha, through a sampler of its own.
public property Texture2D<float4> alphaMap { get { return tex108; } }
/// The resplendent chest's sphere-mapped reflection (rgb) and its shine (w).
public property Texture2D<float4> sphereReflectionMap { get { return tex13; } }
/// The custom iridescence's noise.
public property Texture2D<float4> iridescentNoiseMap { get { return tex98; } }
/// The legendary fish's three colour ramps.
public property Texture2D<float4> fishRampMap1 { get { return tex92; } }
public property Texture2D<float4> fishRampMap2 { get { return tex91; } }
public property Texture2D<float4> fishRampMap3 { get { return tex90; } }
/// The hellcloth's UV distortion (xy, 0..1).
public property Texture2D<float4> distortionMap { get { return tex105; } }
/// The hellcloth's two alpha noises and its dissolve map.
public property Texture2D<float4> noiseMap1 { get { return tex97; } }
public property Texture2D<float4> noiseMap2 { get { return tex98; } }
public property Texture2D<float4> clothDissolveMap { get { return tex94; } }
/// The hellcloth's gradient down the draw's height.
public property Texture2D<float4> heightGradientMap { get { return tex103; } }
/// The mask that moves the hellcloth's colour gradient's V.
public property Texture2D<float4> gradientMaskMap { get { return tex93; } }
/// The colour gradient a hellcloth's noises pick from.
public property Texture2D<float4> colorGradientMap { get { return tex11; } }

// ---- Scenes

/// The parallax scenes' height, which shifts the UV.
public property Texture2D<float4> bumpMap { get { return tex10; } }
/// The multipivot scenes' colour strip.
public property Texture2D<float4> stripColorMap { get { return tex11; } }
/// The growth portal's dissolve.
public property Texture2D<float4> portalDissolveMap { get { return tex94; } }
/// The transmissive web's second mask and its mask.
public property Texture2D<float4> webDetailMap { get { return tex11; } }
public property Texture2D<float4> webMaskMap { get { return tex108; } }
/// The auto test's three greys, picked by LayeredMetalFinish.
public property Texture2D<float4> autoTestMap1 { get { return tex161; } }
public property Texture2D<float4> autoTestMap2 { get { return tex160; } }
public property Texture2D<float4> autoTestMap3 { get { return tex159; } }

/// The procedural apparition's noises and its ramp.
public property Texture2D<float4> ghostWarpMap { get { return tex10; } }
public property Texture2D<float4> ghostNoiseMap { get { return tex42; } }
public property Texture2D<float4> ghostSteerMap { get { return tex159; } }
public property Texture2D<float4> ghostRampNoiseMap { get { return tex197; } }
public property Texture2D<float4> ghostRampMap { get { return tex193; } }
/// The procedural fire chain's warp, its two noises and its ramp.
public property Texture2D<float4> fireWarpMap { get { return tex199; } }
public property Texture2D<float4> fireNoiseMap1 { get { return tex197; } }
public property Texture2D<float4> fireNoiseMap2 { get { return tex198; } }
public property Texture2D<float4> fireRampMap { get { return tex193; } }
/// The remeshes' normal map, unsigned.
public property Texture2D<float4> remeshNormalMap { get { return tex11; } }
/// The scene shadow's top mask, the height that shifts it and its shade.
public property Texture2D<float4> shadowTopMap { get { return tex89; } }
public property Texture2D<float4> shadowHeightMap { get { return tex99; } }
public property Texture2D<float4> shadowShadeMap { get { return tex97; } }

/// The shifting sands' drift and the sand's shading.
public property Texture2D<float4> driftMap { get { return tex10; } }
public property Texture2D<float4> sandMap { get { return tex108; } }
/// The emissive VFX scenes' glow mask.
public property Texture2D<float4> glowMaskMap { get { return tex19; } }
/// The snow's glint noise and its glint mask.
public property Texture2D<float4> glintNoiseMap { get { return tex100; } }
public property Texture2D<float4> glintMap { get { return tex97; } }
/// A curvature map: its edges (high) and cavities (low).
public property Texture2D<float4> curvatureMap { get { return tex108; } }

// ---- Virtual texture

/// The page table and the caches it places a page's tile in.
public property Texture2D<float4> pageTableMap { get { return tex154; } }
public property Texture2D<float4> albedoCacheMap { get { return tex155; } }
public property Texture2D<float4> normalCacheMap { get { return tex156; } }
public property Texture2D<float4> roughMetalCacheMap { get { return tex157; } }
public property Texture2D<float4> flagsAoCacheMap { get { return tex231; } }

// ---- Hatred

/// The Hatred dissolve's map.
public property Texture2D<float4> hatredDissolveMap { get { return tex94; } }
/// Where the flowing detail normal lays over the normal (env::flowNormal).
public property Texture2D<float4> flowNormalMaskMap { get { return tex12; } }

// ---- Banners

/// The blue-noise banners' alpha mask (perm 4).
public property Texture2D<float4> bannerAlphaMaskMap { get { return tex87; } }
/// The heraldry: its base colours' mask, the embroidery, the alpha and five icon layers.
public property Texture2D<float4> heraldryBaseMaskMap { get { return tex93; } }
public property Texture2D<float4> embroideryMap { get { return tex108; } }
public property Texture2D<float4> heraldryAlphaMap { get { return tex103; } }
public property Texture2D<float4> heraldryIconMap1 { get { return tex16; } }
public property Texture2D<float4> heraldryIconMap2 { get { return tex14; } }
public property Texture2D<float4> heraldryIconMap3 { get { return tex12; } }
public property Texture2D<float4> heraldryIconMap4 { get { return tex19; } }
public property Texture2D<float4> heraldryIconMap5 { get { return tex42; } }

// ---- Cinematics

/// The translucency's thickness, and its colour (the burning actors' on emberColorMap).
public property Texture2D<float4> thicknessMap { get { return tex104; } }
public property Texture2D<float4> translucencyColorMap { get { return tex11; } }
public property Texture2D<float4> emberColorMap { get { return tex45; } }
/// A burn's or a reveal's frame (x how far, y where it holds), and an alpha map in its place.
public property Texture2D<float4> frameMap { get { return tex87; } }
public property Texture2D<float4> igcAlphaMap { get { return tex87; } }
/// The blood tears' normal, roughness and colour, and the frame that holds them.
public property Texture2D<float4> bloodNormalMap { get { return tex52; } }
public property Texture2D<float4> bloodRoughnessMap { get { return tex115; } }
public property Texture2D<float4> bloodColorMap { get { return tex45; } }
public property Texture2D<float4> heldFrameMap { get { return tex46; } }
/// The IGC snow's three masks.
public property Texture2D<float4> snowMaskMap1 { get { return tex97; } }
public property Texture2D<float4> snowMaskMap2 { get { return tex98; } }
public property Texture2D<float4> snowMaskMap3 { get { return tex99; } }
/// Neyrelle's two noises, her glow's mask and edge, and her second normal and albedo.
public property Texture2D<float4> neyrelleSharpNoiseMap { get { return tex99; } }
public property Texture2D<float4> neyrelleNoiseMap { get { return tex98; } }
public property Texture2D<float4> neyrelleGlowMaskMap { get { return tex202; } }
public property Texture2D<float4> neyrelleEdgeMap { get { return tex42; } }
public property Texture2D<float4> neyrelleNormalMap { get { return tex51; } }
public property Texture2D<float4> neyrelleAlbedoMap { get { return tex43; } }
/// The blac test's dissolve and second map.
public property Texture2D<float4> blacDissolveMap { get { return tex94; } }
public property Texture2D<float4> blacSecondMap { get { return tex11; } }
/// Neyrelle's sleeve's reveal mask, colour and normal.
public property Texture2D<float4> sleeveMaskMap { get { return tex13; } }
public property Texture2D<float4> sleeveColorMap { get { return tex15; } }
public property Texture2D<float4> sleeveNormalMap { get { return tex49; } }
/// The time of day's night emissive map.
public property Texture2D<float4> nightEmissiveMap { get { return tex13; } }
/// The burning sleeve's frame.
public property Texture2D<float4> sleeveFrameMap { get { return tex97; } }

// ---- Glass and gems

/// How much of a texel is glass.
public property Texture2D<float4> glassMap { get { return tex108; } }
/// The scrolling glass's highlight mask, swept across the bounds.
public property Texture2D<float4> scrollMaskMap { get { return tex204; } }
/// The gem's detail normals, pushed along the view.
public property Texture2D<float4> gemDetailMap { get { return tex49; } }
/// The gem's highlight and glow mask.
public property Texture2D<float4> gemMaskMap { get { return tex45; } }

// ---- Glows

/// Where the mult mask's darkening is squared.
public property Texture2D<float4> darkSquaredMap { get { return tex14; } }
/// A map projected along the world's xy.
public property Texture2D<float4> worldSpaceMap { get { return tex97; } }

/// The turning surfaces' charred maps, and how far each texel has turned.
public property Texture2D<float4> charredAlbedoMap { get { return tex11; } }
public property Texture2D<float4> charredNormalMap { get { return tex47; } }
public property Texture2D<float4> charredRoughnessMap { get { return tex112; } }
public property Texture2D<float4> charredMetalMap { get { return tex116; } }
public property Texture2D<float4> charredAoMap { get { return tex120; } }
public property Texture2D<float4> charredFadeMap { get { return tex14; } }
/// The skinned glow's edge (zw) and its colour's lookup (at the albedo's UV).
public property Texture2D<float4> skinEdgeMap { get { return tex201; } }
/// A colour the albedo is lerped toward, and the mask that pushes the lerp.
public property Texture2D<float4> colorLerpMap { get { return tex13; } }
public property Texture2D<float4> colorLerpMaskMap { get { return tex14; } }
/// The coins' two glint noises.
public property Texture2D<float4> coinNoiseMap1 { get { return tex98; } }
public property Texture2D<float4> coinNoiseMap2 { get { return tex99; } }

// ---- Layers

/// The layered programs' mask: x the paint strokes' and edges', y the occlusion, z mask 1B.
public property Texture2D<float4> layeredMaskMap { get { return tex108; } }
/// Each layer's albedo (w its height), normal and roughness.
public property Texture2D<float4> layer1AlbedoMap { get { return tex11; } }
public property Texture2D<float4> layer2AlbedoMap { get { return tex13; } }
public property Texture2D<float4> layer3AlbedoMap { get { return tex15; } }
public property Texture2D<float4> layer1NormalMap { get { return tex47; } }
public property Texture2D<float4> layer2NormalMap { get { return tex48; } }
public property Texture2D<float4> layer3NormalMap { get { return tex49; } }
public property Texture2D<float4> layer1RoughnessMap { get { return tex112; } }
/// The second layer's metal and occlusion (the directional blends').
public property Texture2D<float4> layer1MetalMap { get { return tex116; } }
public property Texture2D<float4> layer1AoMap { get { return tex120; } }
public property Texture2D<float4> layer2RoughnessMap { get { return tex113; } }
public property Texture2D<float4> layer3RoughnessMap { get { return tex114; } }
/// The layered programs' detail normal map.
public property Texture2D<float4> layerDetailNormalMap { get { return tex49; } }
/// The paint strokes that push the base's V.
public property Texture2D<float4> paintstrokesMap { get { return tex159; } }
/// The noise that breaks the layers' blend.
public property Texture2D<float4> layerNoiseMap { get { return tex97; } }
/// The world-projected noise that breaks the shadow prop's reveal.
public property Texture2D<float4> revealNoiseMap { get { return tex97; } }
/// The alpha-tested programs' alpha map.
public property Texture2D<float4> alphaTestMap { get { return tex19; } }
/// The withering petals' map: x the petal, y the withering.
public property Texture2D<float4> petalMap { get { return tex87; } }
/// The skittering elements: the flow that distorts them, the atlas, its mask, their size and their colour.
public property Texture2D<float4> skitterFlowMap { get { return tex106; } }
public property Texture2D<float4> skitterElementMap { get { return tex105; } }
public property Texture2D<float4> skitterMaskMap { get { return tex16; } }
public property Texture2D<float4> skitterSizeMap { get { return tex99; } }
public property Texture2D<float4> skitterColorMap { get { return tex202; } }

// ---- Light passing through

/// The translucency map: its colour tints the light, its brightness gates it.
public property Texture2D<float4> translucencyMap { get { return tex104; } }

// ---- Belial's fade

/// The noise that breaks the ring's edge.
public property Texture2D<float4> belialNoiseMap { get { return tex46; } }

// ---- Actors and eyes

/// The actors' dissolve mask (`_alphatest_dissolve`, Duriel's gate) and the erode's mask.
public property Texture2D<float4> dissolveMaskMap { get { return tex108; } }
public property Texture2D<float4> erodeMaskMap { get { return tex93; } }
/// The eyes' sclera and its redness, and the iris's colour gradient, shadow and glow.
public property Texture2D<float4> scleraMap { get { return tex11; } }
public property Texture2D<float4> scleraRedMap { get { return tex13; } }
public property Texture2D<float4> irisGradientMap { get { return tex44; } }
public property Texture2D<float4> irisShadowMap { get { return tex89; } }
public property Texture2D<float4> irisGlowMap { get { return tex233; } }
} // namespace diablo4::env
