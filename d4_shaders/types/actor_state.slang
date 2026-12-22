// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The actor's state the character programs read: CBActor (b3, written per draw by
// CBActor_WriteActorParams and the actor draw's setters), the appearance's
// bounds and detail sets (CBAppearance), and the per-texture transforms of
// CBMatTex (b8). Rows are named by what the programs do with them; the names of
// rows whose writer was not followed are [inferred].

#include "prelude.slangh"

namespace diablo4::actor
{
/// CBAppearance 8 and 9: the appearance's bounds, min and max, in the space of
/// the object position interpolant (CBAppearance_WriteBounds).
public float4 boundsMin() { return gAppearance[8]; }
public float4 boundsMax() { return gAppearance[9]; }

/// CBAppearance 14 and 15: for each of the dye mask's eight channels, which
/// detail map set (1..3, 0 none) the channel takes.
public float detailSetOfChannel(uint channel)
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
public float3 hitFlashColor() { return gActor[1].xyz; }
/// Row 2: the tint the flash's fresnel lays over the albedo.
public float3 hitFlashTint() { return gActor[2].xyz; }
/// Row 3: the flash's strength (x, times w), fresnel power (y) and fresnel mode (z: 1 the
/// fresnel, above 1 its inverse, else flat).
public float4 hitFlash() { return gActor[3]; }
/// Row 4: the tint's fresnel mode (y, as row 3's z) and the flash's boost (z).
public float4 hitFlashTintShape() { return gActor[4]; }
/// Row 5: where the hit landed, in view space.
public float3 hitPosition() { return gActor[5].xyz; }
/// Row 7: the highlight's colour (the character fresnel the selection draws).
public float3 highlightColor() { return gActor[7].xyz; }
/// Row 7's w: how much of the highlight an item adds to its albedo.
public float highlightAlbedoWeight() { return gActor[7].w; }

/// Row 19: an NPC's skin recolour: hue turn (x), saturation (y) and value (z) offsets,
/// and a brightness (w).
public float4 skinRecolor() { return gActor[19]; }

/// Rows 10..12: the clipping volume (hair under a helm): row 10 its centre (or a capsule's
/// first end) and radius, row 11 a capsule's second end or a box's rotation (a quaternion),
/// row 12 a box's half extents and the volume's shape.
public float4 clipVolumeA() { return gActor[10]; }
public float4 clipVolumeB() { return gActor[11]; }
public float3 clipVolumeExtents() { return gActor[12].xyz; }
public enum ClipVolumeShape
{
    None = 0,
    Sphere = 1,
    Capsule = 2,
    Box = 3,
}
public ClipVolumeShape clipVolumeShape() { return ClipVolumeShape(asint(gActor[12].w)); }

/// Rows 26..55: ten dye ramps of three colours each; row 26's w is set while dyes apply.
public float4 dyeRamp(uint row) { return gActor[26 + row]; }
public bool dyesOn() { return gActor[26].w > 0.0; }
/// Rows 56..57: each dye's roughness offset.
public float dyeRoughness(uint dye) { return gActor[56 + (dye >> 2)][dye & 3u]; }
/// Row 58's w: the frost's scroll [inferred: time].
public float frostScroll() { return gActor[58].w; }
/// Row 58's xyz [inferred: a skinned effect's values, which a rigid one's vertex
/// carries]: the VFX uber's emissive mask scale (x), UV distortion strength (y) and
/// colour gradient V scale (z).
public float3 vfxValues() { return gActor[58].xyz; }
/// Row 59's x: the actor's bloodiness.
public float bloodiness() { return gActor[59].x; }
/// Row 59's y: above zero, a dead monster's darkening is held off.
public float deathDarkenHeld() { return gActor[59].y; }
/// Row 61: wetness (x), frozen (y), an override colour as RGBA8 (z, its alpha
/// the amount) and the rim glow's strength (w).
public float4 surfaceState() { return gActor[61]; }
/// Row 62: the dissolve: its direction (x, DissolveRun) and progress (y).
public float4 dissolve() { return gActor[62]; }
public enum DissolveRun
{
    Down = 0,
}

/// CBCommon 74's x: how far an item shows as a hostile player's, a red tint and
/// glow [inferred from the item programs; writer not traced].
public float pvpTint() { return gCommon[74].x; }

/// Row 0's x [inferred: an effect's progress]: how far a tendril reaches; the vertex
/// programs pass it on in TEXCOORD3.
[ForceInline] public float effectValue() { return gActor[0].x; }

/// Row 0's y [inferred: the lit trail's soft falloff]: above 0, the local lights' inverse
/// square is kept finite by 1 rather than a ten-thousandth.
[ForceInline] public float effectSoftFalloff() { return gActor[0].y; }

/// Row 0's z [inferred: the effect actor's flipbook clock] (V5 round 3, fork G): the flipbook's
/// frame, its fraction how far toward the next; the vertex program steps the frame's UV by its
/// floor (draw::flipbookFrameSize).
[ForceInline] public float flipbookFrame() { return gActor[0].z; }

/// Row 58's x [inferred]: a chest's glitter.
[ForceInline] public float chestGlitter() { return gActor[58].x; }

/// Row 58's w [inferred: a value per actor]: seeds the vertex programs' motion and picks
/// an IGC emissive's colour off its ramp (frostScroll() reads it too).
[ForceInline] public float animSeed() { return gActor[58].w; }

/// Row 59's x, named for what each program does with it: the death darkening's hold
/// where the program reads no blood (deathDarkenHeld() where it does), a prop's charge,
/// 0..1, a creature's damage, and how far a prop's position blends from its start
/// [inferred, but the first].
[ForceInline] public float deathHold() { return gActor[59].x; }
[ForceInline] public float propCharge() { return gActor[59].x; }
[ForceInline] public float creatureDamage() { return gActor[59].x; }
[ForceInline] public float motionBlend() { return gActor[59].x; }

/// Row 59's z, y and x [inferred: the effect actor's velocity in the world, stored z first]:
/// the `_velocityOffset` forms trail their vertices behind it.
[ForceInline] public float3 effectVelocity() { return gActor[59].zyx; }

/// Row 59's y and z [inferred] (V5 round 3, fork C): a druid's spirit's alpha, and how far
/// it has faded out (its alpha keeps 1 - 0.95 of it).
[ForceInline] public float spiritAlpha() { return gActor[59].y; }
[ForceInline] public float spiritFade() { return gActor[59].z; }

/// Row 59's x [inferred] (V5 round 3, fork V4): how much wider the resurrection ghost's drift
/// sways.
[ForceInline] public float ghostSway() { return gActor[59].x; }

/// Row 59's x [inferred: a count to seven] (`mount_ghost`'s colour pass): how brightly a ghost
/// mount glows.
[ForceInline] public float ghostGlowSteps() { return gActor[59].x; }

/// Rows 63..67: the heraldry's five layers [inferred: each a layer's placement].
[ForceInline] public float4 heraldry(uint layer) { return gActor[63 + layer]; }

/// CBActor 20: how much the recoloured albedo shades the skin tone (x), the body art's
/// strength (y), the skin's glow (z) and how little of the glow and the skin's metal the
/// mask's blue keeps (w) [inferred: the hero's skin choices; writer not traced].
float4 heroSkin() { return gActor[20]; }

/// CBActor 21..23: the skin tone's ramp of three colours [inferred].
float3 heroSkinTone(uint entry) { return gActor[21 + entry].xyz; }

/// CBActor 24: the skin's roughness (y) and metal (z), and the body art's roughness
/// offset (w, 0.5 none) [inferred].
float4 heroSkinSurface() { return gActor[24]; }

/// CBActor 25's x: the body art's metal [inferred].
float heroSkinArtMetal() { return gActor[25].x; }

/// CBActor 58's y: the UV distortion's clock [inferred: time; row 58 is material parameter 104].
float uvClock() { return gActor[58].y; }
} // namespace diablo4::actor

namespace diablo4
{
/// CBMatTex rows r and r+1: a texture's UV transform, u' = x u + y v + w (row r) and
/// v' likewise (row r+1). Which texture is the slot's: the mapper defines its row.
public float2 matTexTransform(uint row, float2 uv)
{
    return float2(mad(gMatTex[row].y, uv.y, gMatTex[row].x * uv.x) + gMatTex[row].w,
                  mad(gMatTex[row + 1].y, uv.y, gMatTex[row + 1].x * uv.x) + gMatTex[row + 1].w);
}

/// matTexTransform with @p shift added to the offset first: u' = (w + shift.x) + (x u + y v),
/// as the water golem's foam takes it.
public float2 matTexTransformShifted(uint row, float2 uv, float2 shift)
{
    return float2((gMatTex[row].w + shift.x) + mad(gMatTex[row].y, uv.y, gMatTex[row].x * uv.x),
                  (gMatTex[row + 1].w + shift.y) + mad(gMatTex[row + 1].y, uv.y, gMatTex[row + 1].x * uv.x));
}
} // namespace diablo4
