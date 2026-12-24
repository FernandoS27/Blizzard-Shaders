// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The constant buffers a G-buffer program reads, at the engine's sizes
// (Renderer_InitDeviceResources_CBTables). The game's programs carry no field
// names, so rows are read in place and named by what the programs do with them.
//
// A material's values live in CBCommon: its pass's scalars packed from float 40
// (row 10) and its vectors from row 36, in the pass's own order. Which value sits
// where is per shader, so for a slot the mapper defines each value the slot's
// shader declares, by its name with the spaces and underscores taken out:
//     D4_MAT_EnvWorldDyeSize=gCommon[15].x   D4_MAT_ColorTint=gCommon[36]
// and a graph reads it as `mat(EnvWorldDyeSize)` (the macro each graph file
// defines). A value its slot's shader does not declare reads 0, so the module
// compiles for every slot and the behaviour check catches a wrong read.

#include "prelude.slangh"

#ifdef D4_TARGET_FLAKES

// The engine target packs the buffers by how often they change, three to a
// stage on every backend: the frame's, the draw's (the instance's rows last,
// TEXCOORDn at row n) and the pose's. The arrays keep their names.
#ifndef D4_VK_CB_BASE
#define D4_VK_CB_BASE 0
#endif

[[vk::binding(D4_VK_CB_BASE + 0, 0)]]
cbuffer D4FrameCB : register(b0)
{
    float4 gStatic[113];
}

[[vk::binding(D4_VK_CB_BASE + 1, 0)]]
cbuffer D4DrawCB : register(b1)
{
    float4 gCommon[80];
    float4 gAppearance[16];
    float4 gActor[69];
    float4 gOther[104];
    float4 gMatTex[192];
    float4 gWind8[27];
    float4 gWind9[25];
    float4 gInstance[18];
}

[[vk::binding(D4_VK_CB_BASE + 2, 0)]]
cbuffer D4PoseCB : register(b2)
{
    float4 gBones[384];
    float4 gTemporalBones[384];
}

// A decal reads no pose either: its record takes its place.
[[vk::binding(D4_VK_CB_BASE + 2, 0)]]
cbuffer D4DecalCB : register(b2)
{
    float4 gDecal[20];
}

// The frame's lights read no pose: their own rows take its place.
[[vk::binding(D4_VK_CB_BASE + 2, 0)]]
cbuffer D4LightsCB : register(b2)
{
    float4 gLights[747];
}

#else

/// b0, 113 rows: the view's.
cbuffer CBStatic : register(b0)
{
    float4 gStatic[113];
}

/// b1, 80 rows: the object's matrices and the material's values.
cbuffer CBCommon : register(b1)
{
    float4 gCommon[80];
}

/// b2, 16 rows: the appearance's.
cbuffer CBAppearance : register(b2)
{
    float4 gAppearance[16];
}

/// b3, 69 rows: the actor's state (hit flash, dissolve, tints).
cbuffer CBActor : register(b3)
{
    float4 gActor[69];
}

/// b4, 104 rows: the pass's other values.
cbuffer CBOther : register(b4)
{
    float4 gOther[104];
}

/// b5 and b6, 384 rows each: the segment's bone palette, 128 bones of three
/// rows (a 3×4 each), this frame's and last frame's.
cbuffer CBBones : register(b5)
{
    float4 gBones[384];
}
cbuffer CBTemporalBones : register(b6)
{
    float4 gTemporalBones[384];
}

/// b8, 192 rows: per-texture values of the material (CBMatTex_Upload).
cbuffer CBMatTex : register(b8)
{
    float4 gMatTex[192];
}

/// b9 and b10: SpeedTree 8's and 9's wind.
cbuffer CBWind8 : register(b9)
{
    float4 gWind8[27];
}
cbuffer CBWind9 : register(b10)
{
    float4 gWind9[25];
}

/// b7, 747 rows: the frame's lights, each kind at rows of its own (point 199,
/// spot 383, capsule 698, character 743, the sun from 0).
cbuffer CBLights : register(b7)
{
    float4 gLights[747];
}

/// b11, 20 rows: an effect decal's record (CBDecalInstance).
cbuffer CBDecalInstance : register(b11)
{
    float4 gDecal[20];
}

#endif

namespace diablo4::scene
{
/// The frame counter: animates the dither's blue noise.
public float frameCount() { return gStatic[10].x; }

/// Row 1.x [inferred: the time in seconds]: the layered char's edge glow pulses with cos(2t).
public float time() { return gStatic[1].x; }

/// The view, rows as stored at 34..37: `mul(view(), p)` is world-space p in view space.
public float4x4 view() { return float4x4(gStatic[34], gStatic[35], gStatic[36], gStatic[37]); }

/// The inverse view, rows as stored at 42..45: `mul(inverseView(), p)` is p in world space.
public float4x4 inverseView() { return float4x4(gStatic[42], gStatic[43], gStatic[44], gStatic[45]); }

/// This frame's projection jitter in xy, last frame's in zw (NDC).
public float4 jitter() { return gStatic[52]; }

/// Row 54 [inferred]: the time of day, 1 by day and 0 by night (x), which emissives blend
/// their night and day strengths by and which boosts the hit flash and the snow's glow;
/// and the weather's wetness (y), which darkens Remesh's albedo by up to a tenth.
[ForceInline] public float daylight() { return gStatic[54].x; }
[ForceInline] public float wetness() { return gStatic[54].y; }

/// How far Helltide drains the world's colour, 0..1.
public float helltideDesaturation() { return gStatic[55].z; }

/// Row 55's x and row 56 [inferred: Helltide's water]: how wet the world is, and the
/// water's colour, toward which the VFX uber turns an effect's albedo.
public float helltideWetness() { return gStatic[55].x; }
public float3 helltideWaterColor() { return gStatic[56].xyz; }

/// Rows 108..109 [inferred: four named global values, row 109 their names'
/// hashes]: the value named @p hash, 0 where none is.
public float namedGlobal(uint hash)
{
    uint4 names = asuint(gStatic[109]);
    float4 values = gStatic[108];
    return (names.x == hash ? 1.0 : 0.0) * values.x + (names.y == hash ? 1.0 : 0.0) * values.y +
           (names.z == hash ? 1.0 : 0.0) * values.z + (names.w == hash ? 1.0 : 0.0) * values.w;
}

/// Row 111's y [inferred: a hostile player's colour, RGB8]: what a PvP-tinted actor's
/// effects turn to.
public float3 hostileColor() { return unpackRgba8(asuint(gStatic[111].y)).xyz; }

/// CBStatic 67 and 68: the sun's colour and its direction in view space; 62's w its
/// strength [inferred from the crystal's highlight; writer not traced].
public float3 sunColor() { return gStatic[67].xyz; }
public float3 sunDirection() { return gStatic[68].xyz; }
public float sunStrength() { return gStatic[62].w; }

/// The projection, rows as stored at 72..75: `mul(projection(), p)` is p in clip space.
public float4x4 projection() { return float4x4(gStatic[72], gStatic[73], gStatic[74], gStatic[75]); }

/// Last frame's view, rows as stored at 38..41 [inferred from its use beside 34..37].
public float4x4 prevView() { return float4x4(gStatic[38], gStatic[39], gStatic[40], gStatic[41]); }

/// Last frame's projection, rows as stored at 80..83.
public float4x4 prevProjection() { return float4x4(gStatic[80], gStatic[81], gStatic[82], gStatic[83]); }

/// Every SampleGrad's gradient scale, x for ddx and y for ddy: 1 at full resolution.
public float2 gradientScale() { return gStatic[107].xy; }

/// The pigment map's projection, CBOther rows 66..69 [inferred: SpeedTree's
/// pixel half reads x and y over the third row it is passed, row 69].
public float4x4 pigmentProjection() { return float4x4(gOther[66], gOther[67], gOther[68], gOther[69]); }

/// Row 0's z [inferred]: how far the sun's skin transmission pulls its map lookup in
/// along the normal.
[ForceInline] public float skinShadowInset() { return gStatic[0].z; }

/// Row 1's y [inferred: seconds]: how long the last frame took; time() and appearance::age()
/// less it are a frame ago.
[ForceInline] public float deltaTime() { return gStatic[1].y; }

/// Row 2: what the lights' diffuse (x) and specular (y) are scaled by, and the light skin
/// and glass let through (w).
[ForceInline] public float diffuseScale() { return gStatic[2].x; }
[ForceInline] public float specularScale() { return gStatic[2].y; }
[ForceInline] public float transmissionScale() { return gStatic[2].w; }

/// Row 3: the SH ambient's scale (x), how far skin wraps n.l, in tenths (y), and what the
/// probe's split sum takes off its cosine (z, 0 in route B).
[ForceInline] public float ambientScale() { return gStatic[3].x; }
[ForceInline] public float skinWrap() { return gStatic[3].y; }
[ForceInline] public float splitSumBias() { return gStatic[3].z; }

/// Row 6: hair's lobes: R (x), the sun's rim (y), TT (z) and the scattered rest (w).
[ForceInline] public float hairReflectionScale() { return gStatic[6].x; }
[ForceInline] public float hairRimScale() { return gStatic[6].y; }
[ForceInline] public float hairTransmissionScale() { return gStatic[6].z; }
[ForceInline] public float hairScatterScale() { return gStatic[6].w; }

/// Row 7: the power of the albedo that tints hair's scatter and rim (x), the luma range
/// its ramp spans (yz), and, above 0, the sun's rim on views that are not back-lit (w).
[ForceInline] public float hairAlbedoPower() { return gStatic[7].x; }
[ForceInline] public float2 hairLumaRange() { return gStatic[7].yz; }
[ForceInline] public float hairRimAlways() { return gStatic[7].w; }

/// Row 8: the sun's rim on hair: its grazing (x) and back-lit (y) powers, and its strength
/// at the luma ramp's dark and bright ends (zw).
[ForceInline] public float4 hairRim() { return gStatic[8]; }

/// Row 9: the strength of hair's scattered rest at the luma ramp's dark (x) and bright (y) end.
[ForceInline] public float hairScatterDark() { return gStatic[9].x; }
[ForceInline] public float hairScatterBright() { return gStatic[9].y; }

/// Rows 11 and 12 [inferred]: the player's position in the world, and a second point
/// props fade near as they do near the player.
[ForceInline] public float3 playerPosition() { return gStatic[11].xyz; }
[ForceInline] public float3 secondPlayerPosition() { return gStatic[12].xyz; }

/// Row 13's xy: the player's position on the screen.
[ForceInline] public float2 playerScreenPosition() { return gStatic[13].xy; }
/// Row 13's z [inferred: the reactive distortion's mask about the player scales by it]: the
/// player's size on the screen.
[ForceInline] public float playerScreenSize() { return gStatic[13].z; }

/// Row @p axis of the inverse view (rows 42..45).
[ForceInline] public float4 inverseViewRow(uint axis) { return gStatic[42 + axis]; }

/// Rows 46 and 47: a pixel's position on the screen [inferred: -1..1].
[ForceInline] public float2 screenFromPixel(float2 pixel) { return (gStatic[47].xy * pixel - gStatic[46].yw) / gStatic[46].xz; }
/// Row 47's xy alone [inferred: one over the target's size]: a pixel's place on the target, 0..1.
[ForceInline] public float2 targetFromPixel(float2 pixel) { return gStatic[47].xy * pixel; }

/// Row 48 [inferred]: where the effects take the eye to be; its z is also the height the
/// scene's gems rise from.
[ForceInline] public float3 vfxEyePosition() { return gStatic[48].xyz; }

/// Rows 49 and 50: the projection's terms gbuffer::viewPositionFromDepth unprojects by.
[ForceInline] public float4 unprojectA() { return gStatic[49]; }
[ForceInline] public float4 unprojectB() { return gStatic[50]; }

/// The view-space z of device depth @p depth: the projection's depth terms inverted
/// (rows 49 and 50, gbuffer::viewPositionFromDepth).
[ForceInline] public float viewZFromDepth(float depth)
{
    float4 r49 = unprojectA(), r50 = unprojectB();
    return (-r49.x - r50.y * depth) / (r50.x * depth + r49.y);
}

/// Row 53: one less the sun's shadow strength (y), and the clouds' shadow strength (z).
[ForceInline] public float sunShadowFloor() { return gStatic[53].y; }
[ForceInline] public float cloudShadowStrength() { return gStatic[53].z; }

/// Row 57 [inferred: the view's billboard facing]: the quaternion a particle without a
/// facing of its own turns by.
[ForceInline] public float4 billboardFacing() { return gStatic[57]; }

/// Row 55's x as Belial's arena reads it [inferred]: its fade's progress
/// (helltideWetness() elsewhere).
[ForceInline] public float arenaFade() { return gStatic[55].x; }

/// Row 58's z: what the darker layer of each pair of cloud shadows is raised by; row
/// 69's w: how far the near pair is blended over the far.
[ForceInline] public float cloudShadowLift() { return gStatic[58].z; }
[ForceInline] public float cloudPairBlend() { return gStatic[69].w; }

/// Row 67's w [inferred]: the alpha an ambient-sun surface takes with the sun's colour.
[ForceInline] public float sunAlpha() { return gStatic[67].w; }

/// Row 88 [inferred]: the local reflection probes give way to the global one with depth z,
/// by saturate(z x + y).
[ForceInline] public float2 probeDepthFade() { return gStatic[88].xy; }

/// Rows 89 and 90 [inferred]: the world's wind, and its gust in xy.
[ForceInline] public float3 worldWind() { return gStatic[89].xyz; }
[ForceInline] public float2 windGust() { return gStatic[90].xy; }

/// Row 95 [inferred: the effects' height fog, as the forward vertex programs measure FOG0]:
/// the distance it starts at (x), the height under which the whole ray fogs (z), and the
/// most of the distance it counts (w).
[ForceInline] public float4 vfxFog() { return gStatic[95]; }

/// Row 96 [inferred]: how a forward effect fades near the players (rows 11 and 12): from
/// its floor (z) at the near distance (x) to whole at the far (y), measured from a point
/// w above each.
[ForceInline] public float4 vfxPlayerFade() { return gStatic[96]; }

/// Row 95's y [inferred]: the effects' fog density, which scales the vertex's density over
/// FOG0's distance in the forward pixel programs (forward::fogTransmittance).
[ForceInline] public float vfxFogDensity() { return gStatic[95].y; }

/// Rows 97 and 98 [inferred: the effects' fog]: its far colour, and its near colour (98.xyz),
/// which the far one takes over across the range 98.w of FOG0.
[ForceInline] public float3 fogFarColor() { return gStatic[97].xyz; }
[ForceInline] public float3 fogNearColor() { return gStatic[98].xyz; }
[ForceInline] public float fogRange() { return gStatic[98].w; }

/// Rows 100 and 101 [inferred: the fog's sun]: its direction in view space (100.xyz) and the
/// power of its glow about it (100.w, 0 none), and the colour the fog turns to toward it.
[ForceInline] public float3 fogSunDirection() { return gStatic[100].xyz; }
[ForceInline] public float fogSunPower() { return gStatic[100].w; }
[ForceInline] public float3 fogSunColor() { return gStatic[101].xyz; }

/// Row 99 [inferred: the froxel fog volume, frame texture 134]: what log2 of a point's depth
/// is divided by for its slice (x), and the volume's strength (y).
[ForceInline] public float4 froxelFog() { return gStatic[99]; }

/// Row 106 [inferred: a local fog volume, frame textures 225..227]: what its thickness is
/// offset by (x), its density (y), its extra extinction (z), its strength (w).
[ForceInline] public float4 localFogVolume() { return gStatic[106]; }

/// Row 2's z [inferred]: what the forward effects scale their emission by over the vertex's
/// light.
[ForceInline] public float emissionScale() { return gStatic[2].z; }

/// Row 107's w: the bias every SampleBias adds to its mip level.
[ForceInline] public float mipBias() { return gStatic[107].w; }

/// Rows 102 and 103 [inferred: the navmesh map (texture 211) laid over the world]: a world
/// point's u and v in it, its x and y by each row's x and y, plus the row's z.
[ForceInline] public float4 navmeshRow(uint row) { return gStatic[102 + row]; }
/// The navmesh map's UV at world point @p ground.
public float2 navmeshUv(float2 ground)
{
    float4 u = navmeshRow(0), v = navmeshRow(1);
    return float2(u.y * ground.y + u.x * ground.x + u.z, v.y * ground.y + v.x * ground.x + v.z);
}

/// Row 33, the water's ripple field (pass texture 20): a square of the ground around the view's
/// focus point (zw), seen from above. A world point's uv in it is ((x, y) - zw) by y about the
/// centre with v flipped; y is one over the field's side (24 units), x one texel.
[ForceInline] public float4 rippleField() { return gStatic[33]; }
} // namespace diablo4::scene

namespace diablo4
{
/// Texture UV slot k's affine transform: rows 4k and 4k + 1 of CBMatTex, each
/// (scale u, scale v, -, offset).
public float2 uvTransform(int transform, float2 uv)
{
    float4 r0 = gMatTex[4 * transform], r1 = gMatTex[4 * transform + 1];
    return float2(mad(r0.y, uv.y, r0.x * uv.x) + r0.w, mad(r1.y, uv.y, r1.x * uv.x) + r1.w);
}

/// Transform k's offset alone: where it takes UV (0, 0).
[ForceInline] public float2 uvTransformOffset(int transform) { return float2(gMatTex[4 * transform].w, gMatTex[4 * transform + 1].w); }
} // namespace diablo4

namespace diablo4::appearance
{
/// The appearance's box [inferred: tilingScaleBB reads them as a centre and a
/// radius]: its centre, local to the instance, and its radius.
public float3 center() { return gAppearance[7].yzw; }
public float radius() { return gAppearance[6].z; }

/// The floor a scene instance's fade is raised to before it scales the dither [inferred].
public float fadeFloor() { return gAppearance[0].z; }

/// CBAppearance 5.x [inferred: the appearance's age, in seconds]: a prop's
/// dissolve runs at its Speed times it.
public float age() { return gAppearance[5].x; }

/// CBAppearance 11, the terrain's virtual texture [inferred from the `_vtex` program]:
/// xy its size in pages (the mip's scale), z a tile's size (low 16 bits) and border
/// (high 16) in the cache, as a uint; w above 0 where the draw has one.
public float4 virtualTexture() { return gAppearance[11]; }

/// CBOther 42 and 43 [inferred]: a view-space position to the virtual texture's 0..1, u and v.
public float4 virtualTextureU() { return gOther[42]; }
public float4 virtualTextureV() { return gOther[43]; }

/// CBAppearance's flags (10.y): a two-sided draw, a mirrored one (the vertex programs
/// flip the bitangent's sign).
public static const uint kTwoSided = 2u;
public static const uint kMirrored = 4u;
public uint flags() { return asuint(gAppearance[10].y); }

/// Row 4 [inferred]: the wind a prop sways in, this frame's (xy) and last frame's (zw).
[ForceInline] public float2 wind() { return gAppearance[4].xy; }
[ForceInline] public float2 lastWind() { return gAppearance[4].zw; }

/// Row 5's y [inferred]: how far the ice has swept over a frozen monster.
[ForceInline] public float frozenSwipe() { return gAppearance[5].y; }

/// Rows 6 and 7 as a baked animation reads them [inferred]: its time, 0..1, this frame
/// (6.x) and last (7.x), and its count of frames (6.w).
[ForceInline] public float animTime() { return gAppearance[6].x; }
[ForceInline] public float lastAnimTime() { return gAppearance[7].x; }
[ForceInline] public float animFrames() { return gAppearance[6].w; }

/// Row 6's y and z as a banner's vertex program reads them [inferred]: where the extent
/// its wave runs along starts and ends (radius() reads z elsewhere).
[ForceInline] public float extentStart() { return gAppearance[6].y; }
[ForceInline] public float extentEnd() { return gAppearance[6].z; }

/// CBOther 5 [inferred: the reactive distortion reads x over y as the screen's aspect]: the
/// view's size.
[ForceInline] public float2 viewSize() { return gOther[5].xy; }

/// CBOther 25 [inferred]: a rope's length (x) and its V's offset (y).
[ForceInline] public float ropeLength() { return gOther[25].x; }
[ForceInline] public float ropeOffset() { return gOther[25].y; }

/// CBOther 23 as the particle programs read it [inferred: the system's draw]: how far a
/// corner's offset bends the normal out (x); above 0, whether the particle turns by its own
/// facing rather than the view's (y); above 0, whether its local lights' inverse square is kept
/// finite by 1 rather than a ten-thousandth (z); above 0.5, whether it is lit (w): its vertex
/// gathers the frame's lights, and its pixel saturates its colour and translucency and moves
/// the exposure's compensation from the colour to the emission.
[ForceInline] public float particleNormalBend() { return gOther[23].x; }
[ForceInline] public float particleOwnFacing() { return gOther[23].y; }
[ForceInline] public float particleSoftFalloff() { return gOther[23].z; }
[ForceInline] public float particleLit() { return gOther[23].w; }

/// CBOther 24 [inferred]: a particle's alignment, its offset in half sizes (xy), which moves
/// the corner by the record's half size; above 0.5, its normal is the world's up (z).
[ForceInline] public float2 particleAlignment() { return gOther[24].xy; }
[ForceInline] public float particleNormalUp() { return gOther[24].z; }

/// CBOther 46..49 [inferred]: the world projected onto the force simulation's map, whole
/// and by row.
[ForceInline] public float4x4 forceSimProjection() { return float4x4(gOther[46], gOther[47], gOther[48], gOther[49]); }
[ForceInline] public float4 forceSimRow(uint row) { return gOther[46 + row]; }
} // namespace diablo4::appearance

namespace diablo4::draw
{
/// The object's world, rows as stored at 2..4 [inferred: the dissolve's box is
/// carried into world space by them].
public float3x4 world() { return float3x4(gCommon[2], gCommon[3], gCommon[4]); }

/// Row 5 [inferred: the world's fourth row, 0 0 0 1 for an affine world]: the lit
/// particles' shadow points take their w from it.
[ForceInline] public float4 worldLastRow() { return gCommon[5]; }

/// The object's view · world, rows as stored at 56..59; last frame's at 48..51.
public float4x4 worldView() { return float4x4(gCommon[56], gCommon[57], gCommon[58], gCommon[59]); }
public float4x4 prevWorldView() { return float4x4(gCommon[48], gCommon[49], gCommon[50], gCommon[51]); }

/// The rows of the inverse of view · world's 3×3, at 6..8: carries normals.
public float3x3 normalMatrix() { return float3x3(gCommon[6].xyz, gCommon[7].xyz, gCommon[8].xyz); }

/// The draw's fade, 70.w: what the dither keeps (DrawItem_DrawMesh's).
public float fade() { return gCommon[70].w; }

/// The pass's alpha-test reference, alphaRef / 255.
public float alphaReference() { return gCommon[71].w; }

/// Row 78 [inferred: the object's world position]: the layered world-position
/// line measures the pixel's height from its .z.
public float4 objectPosition() { return gCommon[78]; }

/// Rows 52..54: the object from the world, world()'s inverse: whole, by row, its
/// rotation, and its z column (the world's up in the object's space).
[ForceInline] public float3x4 objectFromWorld() { return float3x4(gCommon[52], gCommon[53], gCommon[54]); }
[ForceInline] public float4 objectFromWorldRow(uint row) { return gCommon[52 + row]; }
[ForceInline] public float3x3 objectFromWorldRotation() { return float3x3(gCommon[52].xyz, gCommon[53].xyz, gCommon[54].xyz); }
[ForceInline] public float3 worldUpInObject() { return float3(gCommon[52].z, gCommon[53].z, gCommon[54].z); }

/// Row 72 [inferred: the flipbook's sheet, which the flipbook particles step through]: a
/// frame's U and V (xy), the frames in the sheet (z) and, above 0.5, whether it loops (w).
[ForceInline] public float2 flipbookFrameSize() { return gCommon[72].xy; }
[ForceInline] public float flipbookFrameCount() { return gCommon[72].z; }
[ForceInline] public float flipbookLoops() { return gCommon[72].w; }
} // namespace diablo4::draw

namespace diablo4::heightfield
{
/// A height field's draw (`vs_graph_terrain`), as `height_field_water_1_layer_pbr_fwd` reads it
/// [inferred]. CBOther 1's x: the level of detail the patch is drawn at, its grid 2^level times
/// finer than its cells; row 2: its neighbours', past its low and high y and its low and high x.
[ForceInline] public uint level() { return uint(gOther[1].x); }
[ForceInline] public uint4 neighbourLevels() { return uint4(gOther[2]); }

/// CBOther 26: the patch's size in cells (xy), how many texels of its own maps a cell takes (z),
/// and the size its world UV is taken by (w).
[ForceInline] public float2 cells() { return gOther[26].xy; }
[ForceInline] public float detailCells() { return gOther[26].z; }
[ForceInline] public float worldTileSize() { return gOther[26].w; }

/// CBOther 27 and 28: the patch's tile in the atlases it shares with others, along u, each its
/// offset and its size: the height map's (27.xy), the flow map's (28.xy) and the foam's (28.zw).
[ForceInline] public float2 heightTile() { return gOther[27].xy; }
[ForceInline] public float2 flowTile() { return gOther[28].xy; }
[ForceInline] public float2 foamTile() { return gOther[28].zw; }

/// CBCommon 68 and 69: a cell's size in the object, with the height's scale (z), and the patch's
/// corner in cells, with the height's offset (z).
[ForceInline] public float3 cellSize() { return gCommon[68].xyz; }
[ForceInline] public float3 origin() { return gCommon[69].xyz; }
} // namespace diablo4::heightfield

namespace diablo4::decal
{
/// An effect decal's record (the game fills it at 0x1407EBA50). Rows 0..3: the world into its
/// box, -1..1 along each axis, for a row vector.
public float4x4 boxFromWorld() { return float4x4(gDecal[0], gDecal[1], gDecal[2], gDecal[3]); }

/// Row 4: the particle's colour, decoded, and its alpha. Row 5: its auxiliary colour, decoded,
/// and how far it has dissolved.
[ForceInline] public float3 color() { return gDecal[4].xyz; }
[ForceInline] public float alpha() { return gDecal[4].w; }
[ForceInline] public float3 auxColor() { return gDecal[5].xyz; }
[ForceInline] public float dissolveAmount() { return gDecal[5].w; }

/// Row 6: the emissive glow (x), the swipe or the distortion's strength (y) and the colour
/// gradient's V (z), as a particle's values.
[ForceInline] public float glow() { return gDecal[6].x; }
[ForceInline] public float strength() { return gDecal[6].y; }
[ForceInline] public float gradientV() { return gDecal[6].z; }
/// ... and the particle's own seed [inferred] (w).
[ForceInline] public float seed() { return gDecal[6].w; }

/// From row 7, six floats a UV set: the texture's animated transform, u's row and v's. Where
/// @p across, a point of the decal, reads in set @p set.
[ForceInline] float uvTerm(int index) { return gDecal[7 + index / 4][index % 4]; }
public float2 uv(int set, float2 across)
{
    int at = set * 6;
    float2x2 turn = float2x2(uvTerm(at), uvTerm(at + 1), uvTerm(at + 3), uvTerm(at + 4));
    return mul(turn, across) + float2(uvTerm(at + 2), uvTerm(at + 5));
}
/// ... its two parts apart, for a map the game sums in another order.
public float2 uvTurned(int set, float2 across)
{
    int at = set * 6;
    return mul(float2x2(uvTerm(at), uvTerm(at + 1), uvTerm(at + 3), uvTerm(at + 4)), across);
}
public float2 uvShift(int set) { return float2(uvTerm(set * 6 + 2), uvTerm(set * 6 + 5)); }

/// Row 19: the flipbook's frame and the next.
[ForceInline] public float2 flipbookFrames() { return gDecal[19].xy; }
} // namespace diablo4::decal

namespace diablo4::env
{
/// The pass's four Gerstner waves, one per lane of CBOther 30..35.
struct WaterWaves
{
    float4 phase, amplitude, wavenumber, steepness, dirX, dirY;
}

WaterWaves waterWaves()
{
    WaterWaves w;
    w.phase = gOther[30];
    w.amplitude = gOther[31];
    w.wavenumber = gOther[32];
    w.steepness = gOther[33];
    w.dirX = gOther[34];
    w.dirY = gOther[35];
    return w;
}
} // namespace diablo4::env
