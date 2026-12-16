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

implementing d4_shaders;
using namespace diablo4;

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

/// Row 54 [inferred: the weather's wetness]: .y darkens Remesh's albedo by up to a
/// tenth; .x scales the props' wet darkening.
public float4 wetness() { return gStatic[54]; }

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
} // namespace diablo4::appearance

namespace diablo4::draw
{
/// The object's world, rows as stored at 2..4 [inferred: the dissolve's box is
/// carried into world space by them].
public float3x4 world() { return float3x4(gCommon[2], gCommon[3], gCommon[4]); }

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
} // namespace diablo4::draw

