// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The particle vertex programs' pieces (V3, fork V), `vfx_particle_blend_uber_{unlit,lit}`:
// the billboard's corner placed off the record the CPU builds for it
// (`sParticleBillboardGenerateVertexData`, five vertices a quad), its bent normal, and the
// fresnel the pixel half reads. The record, as the programs read it:
//   POSITION  xy the corner's offset from the centre in the quad's plane, before the
//             alignment's; zw the quad's half size, which the alignment (CBOther 24) scales
//   COLOR0    the colour (gamma-encoded) and alpha; COLOR1.w the auxiliary alpha
//   TEXCOORD0..5  one UV set (xy) a map, passed on two to an interpolant
//   TEXCOORD8  the particle's own facing, a quaternion
//   TEXCOORD9  the centre (xyz, in the object's space) and the roll (w, radians)
//   TEXCOORD10 the particle's flat values, passed on as they come
//   TEXCOORD11 xy, over the clip w (y negated), to TEXCOORD1 [inferred]

#include "prelude.slangh"

namespace diablo4::particle
{
/// CBOther 23 [inferred: the system's draw]: how far a corner's offset bends the normal out
/// (x), and, above 0, whether the particle turns by its own facing rather than the view's (y).
[ForceInline] public float normalBend() { return gOther[23].x; }
[ForceInline] public float ownFacing() { return gOther[23].y; }

/// CBOther 24 [inferred]: the alignment's offset in half sizes (xy), which moves the corner by
/// the record's half size; above 0.5, the normal is the world's up (z).
[ForceInline] public float2 alignment() { return gOther[24].xy; }
[ForceInline] public float normalUp() { return gOther[24].z; }

/// CBStatic 57 [inferred: the view's billboard facing]: the quaternion a particle without a
/// facing of its own turns by.
[ForceInline] public float4 viewFacing() { return gStatic[57]; }

/// The quad's frame: the facing @p q turned about its z by the roll @p roll, q · (0, 0, sin h,
/// cos h) at h = -roll / 2.
public float4 rolledFacing(float4 q, float roll)
{
    float h = roll * -0.5;
    float s = sin(h), c = cos(h);
    return float4(c * q.x + s * q.y, c * q.y - s * q.x, c * q.z + s * q.w, c * q.w - s * q.z);
}

/// @p at plus the plane point @p l turned by the (unnormalised) quaternion @p q: q · l · q*,
/// each lane accumulated onto @p at in the program's order.
public float3 placeCorner(float4 q, float3 at, float2 l)
{
    float a = q.w * l.x - q.z * l.y, b = q.z * l.x + q.w * l.y;
    float c = q.x * l.y - q.y * l.x, e = q.x * l.x + q.y * l.y;
    return float3((((at.x - b * q.z) + c * q.y) + e * q.x) + a * q.w, (((at.y - c * q.x) + a * q.z) + e * q.y) + b * q.w,
                  (((at.z - a * q.y) + b * q.x) + e * q.z) + c * q.w);
}

/// The normal of a corner @p l off the quad's centre: the frame @p q's z, leaning out along the
/// turned offset by normalBend() over one more than its length.
public float3 bentNormal(float4 q, float2 l)
{
    float a = q.w * l.x - q.z * l.y, b = q.z * l.x + q.w * l.y;
    float c = q.x * l.y - q.y * l.x, e = q.x * l.x + q.y * l.y;
    float3 r = float3(((c * q.y - b * q.z) + e * q.x) + a * q.w, ((a * q.z - c * q.x) + e * q.y) + b * q.w,
                      ((b * q.x - a * q.y) + e * q.z) + c * q.w);
    float3 z = float3((q.x * q.z + q.w * q.y) * 2.0, (q.y * q.z - q.w * q.x) * 2.0, 1.0 - (q.x * q.x + q.y * q.y) * 2.0);
    float k = (1.0 / (sqrt((r.x * r.x + r.y * r.y) + r.z * r.z) + 1.0)) * normalBend();
    return normalize(float3(k * r.x + z.x, k * r.y + z.y, k * r.z + z.z));
}

/// The fresnel the pixel half reads: |n.z| of the object-space normal @p n carried through the
/// world rows and the view, to Fresnel Power, turned by Fresnel Inverse.
public float fresnel(float3 n)
{
    float3 viewN = mul((float3x3)scene::view(), mul((float3x3)draw::world(), n));
    float facing = exp2(log2(abs(dot(float3(0.0, 0.0, 1.0), viewN))) * mat(FresnelPower));
    return invertBy(facing, mat(FresnelInverse));
}

/// UV set @p k of the record (TEXCOORD0..5).
[ForceInline]
public float2 uvSet(VertexIn v, int k)
{
    switch (k)
    {
    case 0: return v.texcoord0().xy;
    case 1: return v.texcoord1().xy;
    case 2: return v.texcoord2().xy;
    case 3: return v.texcoord3().xy;
    case 4: return v.texcoord4().xy;
    default: return v.texcoord5().xy;
    }
}
} // namespace diablo4::particle

/// The particle programs' interpolants from TEXCOORD7: the record's UV sets, its flat values
/// and the fresnel the root computed; and the auxiliary alpha TEXCOORD2.w carries.
public interface IParticleUvs
{
    static float auxAlpha(VertexIn v);
    static void vertex(VertexIn v, float fresnel, inout Interpolants o);
}

/// What a particle's light passes the pixel half (TEXCOORD4..6), from the vertex's view and
/// clip points and its view-space normal.
public interface IParticleLight
{
    static void light(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o);
}
