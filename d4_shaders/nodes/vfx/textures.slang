// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX graphs' maps by what they hold (graphs/vfx/). A slot whose meaning changes
// between effects has one alias per meaning.

#include "prelude.slangh"

namespace diablo4::vfx
{
/// The colour, or the colour read along a gradient.
public property Texture2D<float4> colorMap { get { return tex11; } }
/// A Houdini VAT's colours, a row a frame.
public property Texture2D<float4> vatColorMap { get { return tex11; } }
/// The shape (alpha 1).
public property Texture2D<float4> shapeMap { get { return tex12; } }
/// The hydra's emissive swipe, its glint, and its intro.
public property Texture2D<float4> swipeMap { get { return tex12; } }
public property Texture2D<float4> glintMap { get { return tex13; } }
public property Texture2D<float4> introMap { get { return tex14; } }
/// The normal, and a detail normal blended into it.
public property Texture2D<float4> normalMap { get { return tex47; } }
public property Texture2D<float4> detailNormalMap { get { return tex48; } }
/// A colour gradient of the effect's own, and the dissolve edge's.
public property Texture2D<float4> gradientMap { get { return tex89; } }
public property Texture2D<float4> edgeGradientMap { get { return tex90; } }
/// The damage remap's ramp, over saturation and value.
public property Texture2D<float4> damageRampMap { get { return tex91; } }
/// The colour gradient's mask on its V.
public property Texture2D<float4> colorMaskMap { get { return tex93; } }
/// The dissolve.
public property Texture2D<float4> dissolveMap { get { return tex94; } }
/// Noise 1 (also a noise mask) and noise 2.
public property Texture2D<float4> noiseMap1 { get { return tex97; } }
public property Texture2D<float4> noiseMap2 { get { return tex98; } }
/// The goop's surface glow.
public property Texture2D<float4> surfaceGlowMap { get { return tex99; } }
/// The UV distortion's first and second maps.
public property Texture2D<float4> distortionMap1 { get { return tex105; } }
public property Texture2D<float4> distortionMap2 { get { return tex106; } }
/// The hatred trail's tip, the goop's depth, and the mask the hydra's normals blend by.
public property Texture2D<float4> tipMap { get { return tex108; } }
public property Texture2D<float4> depthMap { get { return tex108; } }
public property Texture2D<float4> normalBlendMap { get { return tex108; } }
/// The PBR maps.
public property Texture2D<float4> roughnessMap { get { return tex112; } }
public property Texture2D<float4> metalMap { get { return tex116; } }
public property Texture2D<float4> aoMap { get { return tex120; } }
/// The sphere map the view's reflection reads.
public property Texture2D<float4> sphereMap { get { return tex4; } }
/// The goop puddle's rim warp, two lanes a pulse blends.
public property Texture2D<float4> rimWarpMap { get { return tex10; } }
/// The lit trail's second alpha (`_Alpha2Add`).
public property Texture2D<float4> alpha2Map { get { return tex14; } }
/// The G-buffer particle's alpha swipe.
public property Texture2D<float4> alphaSwipeMap { get { return tex16; } }
/// The G-buffer particle's emissive mask, which takes its colour toward Emissive Color.
public property Texture2D<float4> emissiveTintMap { get { return tex201; } }
/// The lit `_flow` particle's flow maps: each texel the UV its set flows toward (V5, fork F).
public property Texture2D<float4> flowUvMap1 { get { return tex105; } }
public property Texture2D<float4> flowUvMap2 { get { return tex106; } }
/// The unlit `_emissive` particle's glow mask, which scales its emission (V5, fork E).
public property Texture2D<float4> emissiveGlowMask { get { return tex201; } }
/// The chromatic aberration's width: how far apart the noises' three taps are read (V5, fork E).
public property Texture2D<float4> aberrationMap { get { return tex107; } }
/// The lightning's bolt, read where the distortion map throws it (V5, fork E).
public property Texture2D<float4> boltMap { get { return tex108; } }
/// The polar `_twoDissolve` particle's second dissolve, on noise 2's texture (V5, fork E).
public property Texture2D<float4> dissolveMap2 { get { return tex98; } }
/// The lit `_fakeDoF` particle's shape out of focus [inferred], which it shows up close
/// (V5, fork F).
public property Texture2D<float4> blurredShapeMap { get { return tex14; } }
/// The lit `_fakeReflection` particle's reflection [inferred]: read where the view, bent by the
/// normal map, reflects off it (V5, fork F).
public property Texture2D<float4> fakeReflectionMap { get { return tex45; } }
/// The lit `_reactiveDistortion` particle's mask about the player [inferred]: read on the screen
/// about the player's position, it gates the second distortion (V5, fork F).
public property Texture2D<float4> playerDistortionMask { get { return tex107; } }
/// The `_twoAlpha` trail's blend between its shape (white) and its second alpha [inferred]; it
/// also takes the noise toward white (V5 round 2, fork T).
public property Texture2D<float4> alphaBlendMask { get { return tex87; } }
/// The candle's mask on its two distortions [inferred]: where it is black, the flame keeps
/// still (V5 round 2, fork U).
public property Texture2D<float4> distortionMask { get { return tex107; } }
/// The old particles' (`DEPRECATED_particle_*`) shape on the albedo's texture (`_add_*`), their
/// alpha shape (`_cGrad_aGrad`, `_uvDist2x`, the morph's first), the shape the morph blends
/// toward, on the world dye mask's texture [inferred], and the gradient their alpha is read
/// along (V5 round 2, fork D).
public property Texture2D<float4> albedoShapeMap { get { return albedo; } }
public property Texture2D<float4> alphaShapeMap { get { return tex108; } }
public property Texture2D<float4> morphShapeMap { get { return worldDyeMask; } }
public property Texture2D<float4> alphaGradientMap { get { return tex90; } }
/// `_uvDist2x`'s two alpha noises, on the shape's and the second alpha's textures (V5 round 2,
/// fork D).
public property Texture2D<float4> alphaNoiseMap1 { get { return tex12; } }
public property Texture2D<float4> alphaNoiseMap2 { get { return tex14; } }
/// The old lit flipbook's sheet, its frames along U, and the mask the vertex's alpha cuts it by,
/// on the world dye mask's texture [inferred] (V5 round 2, fork U).
public property Texture2D<float4> flipbookSheet { get { return tex108; } }
public property Texture2D<float4> flipbookCutMask { get { return worldDyeMask; } }
/// A mesh rope's colour, on the albedo's texture (V5 round 3, fork C).
public property Texture2D<float4> ropeColorMap { get { return albedo; } }
/// The plain weapon trails' alpha noise [inferred] (V5 round 3, fork C).
public property Texture2D<float4> trailNoiseMap { get { return tex42; } }
/// The lit transparent surface's clip mask: cut where half or under (V5 round 3, fork E).
public property Texture2D<float4> clipMaskMap { get { return tex101; } }
/// The spirit realm's veil, wrapped around the bounds' axis (V5 round 3, fork E).
public property Texture2D<float4> spiritVeilMap { get { return tex204; } }
/// The IGC lit PBR's clip mask, on the albedo's UV: cut where half or under (V5 round 3, fork E).
public property Texture2D<float4> igcClipMaskMap { get { return tex87; } }
/// The distorted prop's alpha, its red (V5 round 3, fork E).
public property Texture2D<float4> distortAlphaMap { get { return tex19; } }
/// The blood transformation's alpha noise, by the vertex's dissolve [inferred] (V5 round 3, fork E).
public property Texture2D<float4> transformNoiseMap { get { return tex14; } }
/// The uber portal's rings, read three times as they scroll across its disc, and its two
/// heights, summed into the parallax that sinks them [inferred] (V5 round 3, fork U).
public property Texture2D<float4> portalRingMap { get { return tex45; } }
public property Texture2D<float4> portalHeightMap1 { get { return tex106; } }
public property Texture2D<float4> portalHeightMap2 { get { return tex107; } }
/// The uber portal's colour gradients: along its noise, and along its rings, whose alpha lays
/// the rings' over the colour (V5 round 3, fork U).
public property Texture2D<float4> portalNoiseGradientMap { get { return tex90; } }
public property Texture2D<float4> portalRingGradientMap { get { return tex89; } }
/// The bubble barrier's soft ramp, read along the first UV's u at the soft fade's inverse: its
/// rim against what it meets [inferred] (V5 round 3, fork U).
public property Texture2D<float4> bubbleSoftRamp { get { return tex14; } }
/// The hell portal's embers: two noises over the screen, zoomed by the eye's distance, whose
/// product is masked by the world dye mask's blue [inferred] (V5 round 3, fork U).
public property Texture2D<float4> portalEmberMap1 { get { return tex15; } }
public property Texture2D<float4> portalEmberMap2 { get { return tex13; } }
/// The treasure goblin's and the invasion's portal surfaces (graphs/vfx/actor_custom.slang): the
/// shape that drives their colour and alpha, the masks and the cut that take their alpha, the
/// energy that drives their gradient and glow, the warp that moves it, and a streak noise
/// [inferred] (V5 round 3, fork U).
public property Texture2D<float4> customShapeMap { get { return tex12; } }
public property Texture2D<float4> customMaskMap { get { return tex14; } }
public property Texture2D<float4> customCutMap { get { return tex16; } }
public property Texture2D<float4> customEnergyMap { get { return tex201; } }
public property Texture2D<float4> customWarpMap { get { return tex10; } }
public property Texture2D<float4> customNoiseMap { get { return tex42; } }
/// The hell portal topper's point on its colour gradient (gradientMap), its red [inferred]
/// (V5 round 3, fork U).
public property Texture2D<float4> portalTopperIndexMap { get { return tex120; } }
/// The cinematics' motion-vector flipbook's atlases: the motion that carries each frame toward
/// the next (red and green, green flipped), its alpha (red) and its colour (V5 round 3, fork G).
public property Texture2D<float4> flipbookMotionMap { get { return tex10; } }
public property Texture2D<float4> flipbookAlphaMap { get { return tex12; } }
public property Texture2D<float4> flipbookColorMap { get { return tex13; } }
/// The world boss's spawn pools' colour, which the colour map tints, and their alpha
/// (V5 round 3, fork H).
public property Texture2D<float4> spawnPoolMap { get { return tex13; } }
public property Texture2D<float4> spawnPoolAlphaMap { get { return tex108; } }
/// The death screen's edge, whose dark keeps its alpha (by Alpha Brightness), and its
/// ripple mask (Mask 1) [inferred] (V5 round 3, fork H).
public property Texture2D<float4> screenEdgeMap { get { return tex19; } }
public property Texture2D<float4> rippleMaskMap { get { return tex108; } }
/// The cinematics' six-way lit volume's alpha, where its light map's own is not used
/// [inferred] (V5 round 3, fork H).
public property Texture2D<float4> volumeAlphaMap { get { return tex19; } }
/// The school fire's flame mask, which its glow and alpha grow by [inferred] (V5 round 3,
/// fork H).
public property Texture2D<float4> flameMaskMap { get { return tex19; } }
/// The scale wipe's maps, which with its swipe (alphaSwipeMap) make its alpha: the swipe's
/// edge, the noise that eats both, and the mask squared over them [inferred] (V5 round 3,
/// fork H).
public property Texture2D<float4> wipeEdgeMap { get { return tex19; } }
public property Texture2D<float4> wipeNoiseMap { get { return tex14; } }
public property Texture2D<float4> wipeMaskMap { get { return tex42; } }
/// The world boss's spawn crack: the glint its reflected view reads, the mask that eases its
/// normal and colour in, and its dissolve [inferred] (V5 round 3, fork H).
public property Texture2D<float4> crackGlintMap { get { return tex15; } }
public property Texture2D<float4> crackMaskMap { get { return tex46; } }
public property Texture2D<float4> crackDissolveMap { get { return tex43; } }
/// The boss portal's maps (V5 round 3, fork L2) [inferred]: the warp that moves its swirl, the
/// swirl (read twice, the second turned a quarter to twist the first), the shape and the colour
/// mask that take the gradient and the colour, the mask of Color Tint, the mask that steadies the
/// glow, the emissive mask (also its alpha), and the unlit form's shade over its colour.
public property Texture2D<float4> bossPortalWarpMap { get { return tex10; } }
public property Texture2D<float4> bossPortalSwirlMap { get { return tex99; } }
public property Texture2D<float4> bossPortalShapeMap { get { return tex108; } }
public property Texture2D<float4> bossPortalColorMask { get { return dyeMaskMap; } }
public property Texture2D<float4> bossPortalTintMask { get { return tex93; } }
public property Texture2D<float4> bossPortalGlowMask { get { return tex100; } }
public property Texture2D<float4> bossPortalEmissiveMask { get { return worldDyeMask; } }
public property Texture2D<float4> bossPortalShadeMask { get { return tex120; } }
/// The resurrection ghosts' third alpha mask, over the two noises' (V5 round 3, fork L2)
/// [inferred].
public property Texture2D<float4> ghostAlphaMask { get { return tex19; } }
/// The chain lightning's alpha mask over its noises, and the map that eases its alpha's power
/// (V5 round 3, fork L1) [inferred].
public property Texture2D<float4> lightningMaskMap { get { return tex16; } }
public property Texture2D<float4> lightningPowerMap { get { return tex42; } }
/// The three-noise forms' noise 3, multiplied into the shape's and the alpha's noise (V5 round 3,
/// fork L3).
public property Texture2D<float4> noiseMap3 { get { return tex118; } }
/// The additive-mask uber's second colour, the mask that lays it over the colour, and the second
/// emissive mask the same mask takes the glow toward (V5 round 3, fork L5) [inferred].
public property Texture2D<float4> additiveColorMap { get { return tex13; } }
public property Texture2D<float4> additiveMaskMap { get { return tex16; } }
/// The unique decals' mask (V7).
public property Texture2D<float4> decalMaskMap { get { return tex19; } }
public property Texture2D<float4> additiveGlowMap { get { return tex202; } }
/// The druid storm's flash mask, where the flash lights the colour and the glow (V5 round 3,
/// fork L4) [inferred].
public property Texture2D<float4> flashMask { get { return tex202; } }
/// Lilith's cascade's character dissolve swipe, over Character Dissolve Swipe (V5 round 3, fork
/// L4) [inferred].
public property Texture2D<float4> characterSwipeMap { get { return tex46; } }
/// The wings' noise mask, how much of noise 1 the shape keeps by Alpha Noise Mask Influence (V5
/// round 3, fork L4) [inferred].
public property Texture2D<float4> noiseMaskMap { get { return tex87; } }
/// The combined death screen's cut, whose dark keeps its gradient, and its wisps, a noise read
/// about the screen's centre (V5 round 3, fork L4) [inferred].
public property Texture2D<float4> screenCutMap { get { return tex16; } }
public property Texture2D<float4> screenWispMap { get { return tex42; } }
/// The golden ghost hair's maps (V5 round 5, fork T2): the distortion that pushes its UVs; the
/// vertex program's sway map, whose green is the hair's phase and whose blue masks its alpha
/// [inferred]; its two alpha noises, and a third that lifts them.
public property Texture2D<float4> hairDistortionMap { get { return tex10; } }
public property Texture2D<float4> hairSwayMap { get { return worldDyeMask; } }
public property Texture2D<float4> hairNoiseMap1 { get { return tex14; } }
public property Texture2D<float4> hairNoiseMap2 { get { return tex12; } }
public property Texture2D<float4> hairAlphaNoiseMap { get { return tex108; } }
/// Mephisto's veins' maps (V5 round 5, fork M) [inferred]: how far along a vein each texel is, which
/// the scalar frame's wipes reach (and, on the veins' own set, their pulse); the overdrive that
/// lifts the frames; the body's glow and detail, which darken the emission; the mask, the glow's
/// green and the tint's blue; and the veins' normal.
public property Texture2D<float4> veinFrameMap { get { return tex16; } }
public property Texture2D<float4> veinOverdriveMap { get { return tex99; } }
public property Texture2D<float4> veinGlowMap { get { return tex100; } }
public property Texture2D<float4> veinDetailMap { get { return tex42; } }
public property Texture2D<float4> veinMaskMap { get { return tex13; } }
public property Texture2D<float4> veinNormalMap { get { return tex49; } }
/// Mephisto's UDIM veins' maps (V5 round 5, fork M) [inferred]: the height, which offsets the
/// tiles' and the tertiary veins' UVs along the view and lights the tertiary veins; and the six
/// tiles uv2's whole u picks among (red the tint's mask, green B the glow's, blue how far along a
/// vein, alpha A the outer glow's), the first on the albedo's texture.
public property Texture2D<float4> veinHeightMap { get { return tex209; } }
public property Texture2D<float4> veinTileMap0 { get { return albedo; } }
public property Texture2D<float4> veinTileMap1 { get { return tex13; } }
public property Texture2D<float4> veinTileMap2 { get { return tex15; } }
public property Texture2D<float4> veinTileMap3 { get { return tex116; } }
public property Texture2D<float4> veinTileMap4 { get { return tex117; } }
public property Texture2D<float4> veinTileMap5 { get { return tex118; } }
/// The burning body's noise, raised to its dissolve's powers (V5 round 5, fork T2).
public property Texture2D<float4> fireNoiseMap { get { return tex12; } }
/// The deprecated lit uber's shape mask, which the shape is multiplied by (V5 round 5, fork T2)
/// [inferred].
public property Texture2D<float4> shapeMaskMap { get { return tex14; } }
/// The screen particles' maps (V6, fork P): where the cinematics' flow pushes the distortion maps,
/// and the motion blurs' shape.
public property Texture2D<float4> flowMaskMap { get { return tex107; } }
public property Texture2D<float4> blurShapeMap { get { return tex108; } }
/// The screen trails' maps (V6, fork P): the old trail's vector and its shape; and what covers the
/// blurring strip, its profile on the strip's own UV and the mask that scrolls over it.
public property Texture2D<float4> trailWarpMap { get { return tex10; } }
public property Texture2D<float4> trailWarpShapeMap { get { return tex108; } }
public property Texture2D<float4> trailBlurProfileMap { get { return tex14; } }
public property Texture2D<float4> trailBlurMaskMap { get { return tex16; } }
/// The push the distortion spheres and passes bend the scene by, read as a sphere map, and the
/// `_singlePass` sphere's alpha mask (V6, fork A).
public property Texture2D<float4> distortionSphereMap { get { return tex10; } }
public property Texture2D<float4> distortionSphereMask { get { return tex19; } }
/// The masked distortion's push, read at its own UV (V6, fork A).
public property Texture2D<float4> screenPushMap { get { return tex10; } }
/// The sightless eye's alpha, and the clip map whose alpha cuts it (V6, fork A) [inferred].
public property Texture2D<float4> eyeAlphaMap { get { return tex19; } }
public property Texture2D<float4> eyeClipMap { get { return tex108; } }
/// The apparitions' noise, which drifts over the screen (V6, fork A).
public property Texture2D<float4> apparitionNoiseMap { get { return tex159; } }
/// The legendary fish's glitter: its mask, which also picks its colour, and its twinkle (later
/// passes, fork S) [inferred].
public property Texture2D<float4> glitterMaskMap { get { return tex46; } }
public property Texture2D<float4> glitterMap { get { return tex42; } }
/// The mount's inner glow, wrapped around its bounds (later passes, fork S) [inferred].
public property Texture2D<float4> innerGlowMap { get { return worldDye; } }
/// The cinematics' eye glow masks (later passes, fork S) [inferred].
public property Texture2D<float4> eyeGlowMask1 { get { return tex201; } }
public property Texture2D<float4> eyeGlowMask2 { get { return tex202; } }
public property Texture2D<float4> eyeGlowMask3 { get { return tex203; } }
/// The lit spheres' picture of a mirror ball (later passes, fork S) [inferred].
public property Texture2D<float4> mirrorBallMap { get { return albedo; } }
/// The spirit realm's maps (later passes, fork U) [inferred]: the noise that throws its normal and
/// its smoke, the tone that steps its colour along the gradient, the smoke that lets the gradient
/// over the taint, and the taint's own mask.
public property Texture2D<float4> spiritDistortionMap { get { return tex99; } }
public property Texture2D<float4> spiritToneMap { get { return tex45; } }
public property Texture2D<float4> spiritSmokeMap { get { return tex100; } }
public property Texture2D<float4> spiritTaintMap { get { return tex198; } }
/// The ice armor's second emissive mask (later passes, fork U) [inferred].
public property Texture2D<float4> iceGlowMask { get { return tex201; } }
/// The keyhole's noises around its bounds (later passes, fork G) [inferred]: the slow one at half
/// the tiling, and the one that falls through it.
public property Texture2D<float4> keyholeSlowNoiseMap { get { return tex159; } }
public property Texture2D<float4> keyholeNoiseMap { get { return tex160; } }
/// The golden ghost's colour's sparkles (red their light, green their phase) and what pushes its
/// emissive mask (later passes, fork G) [inferred].
public property Texture2D<float4> veilSparkleMap1 { get { return tex99; } }
public property Texture2D<float4> veilSparkleMap2 { get { return tex98; } }
public property Texture2D<float4> veilDistortionMap { get { return tex10; } }
/// The weapon trail's swipe where the trail smears the scene (`vfx_actor_weaponTrail_blur`; the
/// later blur, fork A) [inferred].
public property Texture2D<float4> trailBlurSwipeMap { get { return tex44; } }
/// Where the portals' smears point, in their surface's tangent space, and the hell portal topper's
/// mask over the whole screen (the later blur, fork A) [inferred].
public property Texture2D<float4> portalMotionMap1 { get { return tex105; } }
public property Texture2D<float4> portalMotionMap2 { get { return tex106; } }
public property Texture2D<float4> topperScreenMask { get { return tex46; } }
/// The wobbling layered piece's warp, laid across it along the view's axes (the later blur, fork A).
public property Texture2D<float4> wobbleWarpMap { get { return tex10; } }
/// The cinematics' blood's motion, over its own UV: how the scene behind it smears (the later
/// blur, fork C) [inferred].
public property Texture2D<float4> bloodMotionMap { get { return worldDye; } }
/// What bends the scene behind the later distortions (fork B) [inferred]: through the mount's
/// glass, a normal map wrapped around its bounds; about the mirage, read as a sphere map; the
/// water golem's push, over the screen from its warped mask.
public property Texture2D<float4> glassWarpMap { get { return tex49; } }
public property Texture2D<float4> mirageBendMap { get { return tex106; } }
public property Texture2D<float4> golemPushMap { get { return tex10; } }
public property Texture2D<float4> golemPushMask { get { return tex44; } }
public property Texture2D<float4> golemWarpMap { get { return tex159; } }
/// The water over a height field (the later distortion, fork B) [inferred]: its normal, the curls
/// its foam swirls in, and where the patch has foam (y).
public property Texture2D<float4> fieldNormalMap { get { return tex10; } }
public property Texture2D<float4> fieldCurlMap { get { return tex45; } }
public property Texture2D<float4> fieldFoamMap { get { return tex108; } }
} // namespace diablo4::vfx
