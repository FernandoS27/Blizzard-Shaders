// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The actor's state the character programs read: CBActor (b3, written per draw by
// CBActor_WriteActorParams and the actor draw's setters), the appearance's
// bounds and detail sets (CBAppearance), and the per-texture transforms of
// CBMatTex (b8). Rows are named by what the programs do with them; the names of
// rows whose writer was not followed are [inferred].

implementing d4_shaders;

/// CBAppearance 8 and 9: the appearance's bounds, min and max, in the space of
/// the object position interpolant (CBAppearance_WriteBounds).
public float4 d4BoundsMin() { return gAppearance[8]; }
public float4 d4BoundsMax() { return gAppearance[9]; }

/// CBAppearance 14 and 15: for each of the dye mask's eight channels, which
/// detail map set (1..3, 0 none) the channel takes.
public float d4DetailSetOfChannel(uint channel)
{
    switch (channel)
    {
    case 1: return gAppearance[14].x;
    case 2: return gAppearance[14].y;
    case 3: return gAppearance[14].z;
    case 4: return gAppearance[14].w;
    case 5: return gAppearance[15].x;
    case 6: return gAppearance[15].y;
    case 7: return gAppearance[15].z;
    case 8: return gAppearance[15].w;
    default: return 0.0;
    }
}

/// Row 1: the hit flash's colour.
public float3 d4HitFlashColor() { return gActor[1].xyz; }
/// Row 2: the tint the flash's fresnel lays over the albedo.
public float3 d4HitFlashTint() { return gActor[2].xyz; }
/// Row 3: the flash's strength (x, times w), fresnel power (y) and fresnel mode (z: 1 the
/// fresnel, above 1 its inverse, else flat).
public float4 d4HitFlash() { return gActor[3]; }
/// Row 4: the tint's fresnel mode (y, as row 3's z) and the flash's boost (z).
public float4 d4HitFlashTintShape() { return gActor[4]; }
/// Row 5: where the hit landed, in view space.
public float3 d4HitPosition() { return gActor[5].xyz; }
/// Row 7: the highlight's colour (the character fresnel the selection draws).
public float3 d4HighlightColor() { return gActor[7].xyz; }
/// Row 7's w: how much of the highlight an item adds to its albedo.
public float d4HighlightAlbedoWeight() { return gActor[7].w; }

/// Row 19: an NPC's skin recolour: hue turn (x), saturation (y) and value (z) offsets,
/// and a brightness (w).
public float4 d4SkinRecolor() { return gActor[19]; }

/// Rows 10..12: the clipping volume (hair under a helm): row 10 its centre (or a capsule's
/// first end) and radius, row 11 a capsule's second end or a box's rotation (a quaternion),
/// row 12 a box's half extents and the volume's kind (1 sphere, 2 capsule, 3 box).
public float4 d4ClipVolumeA() { return gActor[10]; }
public float4 d4ClipVolumeB() { return gActor[11]; }
public float3 d4ClipVolumeExtents() { return gActor[12].xyz; }
public int d4ClipVolumeKind() { return asint(gActor[12].w); }

/// Rows 26..55: ten dye ramps of three colours each; row 26's w is set while dyes apply.
public float4 d4DyeRamp(uint row) { return gActor[26 + row]; }
public bool d4DyesOn() { return gActor[26].w > 0.0; }
/// Rows 56..57: each dye's roughness offset.
public float d4DyeRoughness(uint dye) { return gActor[56 + (dye >> 2)][dye & 3u]; }
/// Row 58's w: the frost's scroll [inferred: time].
public float d4FrostScroll() { return gActor[58].w; }
/// Row 58's xyz [inferred: a skinned effect's values, which a rigid one's vertex
/// carries]: the VFX uber's emissive mask scale (x), UV distortion strength (y) and
/// colour gradient V scale (z).
public float3 d4ActorVfxValues() { return gActor[58].xyz; }
/// Row 59's x: the actor's bloodiness.
public float d4Bloodiness() { return gActor[59].x; }
/// Row 59's y: above zero, a dead monster's darkening is held off.
public float d4DeathDarkenHeld() { return gActor[59].y; }
/// Row 61: wetness (x), frozen (y), an override colour as RGBA8 (z, its alpha
/// the amount) and the rim glow's strength (w).
public float4 d4ActorSurfaceState() { return gActor[61]; }
/// Row 62: the dissolve: its direction (x, 0 runs downward) and progress (y).
public float4 d4ActorDissolve() { return gActor[62]; }

/// CBCommon 74's x: how far an item shows as a hostile player's, a red tint and
/// glow [inferred from the item programs; writer not traced].
public float d4PvpTint() { return gCommon[74].x; }

/// CBMatTex rows r and r+1: a texture's UV transform, u' = x u + y v + w (row r) and
/// v' likewise (row r+1). Which texture is the slot's: the mapper defines its row.
public float2 d4MatTexTransform(uint row, float2 uv)
{
    return float2(mad(gMatTex[row].y, uv.y, gMatTex[row].x * uv.x) + gMatTex[row].w,
                  mad(gMatTex[row + 1].y, uv.y, gMatTex[row + 1].x * uv.x) + gMatTex[row + 1].w);
}
