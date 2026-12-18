// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The particle vertex programs' pieces (V3/V4, fork V), roots/vfx/particle_vs.slang's and
// particle_gbuffer_vs.slang's: the billboard's corner placed off the record the CPU builds for
// it (`sParticleBillboardGenerateVertexData`, five vertices a quad), its bent normal, and the
// fresnel the pixel half reads. The record, as the programs read it:
//   POSITION  xy the corner's offset from the centre in the quad's plane, before the
//             alignment's; zw the quad's half size, which the alignment scales
//   COLOR0    the colour (gamma-encoded) and alpha; COLOR1.w the auxiliary alpha
//   TEXCOORD0..5  one UV set (xy) a map, passed on two to an interpolant
//   TEXCOORD8  the particle's own facing, a quaternion
//   TEXCOORD9  the centre (xyz, in the object's space) and the roll (w, radians)
//   TEXCOORD10 the particle's flat values, passed on as they come
//   TEXCOORD11 xy, over the clip w (y negated), to TEXCOORD1 [inferred]

#include "prelude.slangh"

namespace diablo4::particle
{
/// The quad's frame: the facing @p q turned about its z by the roll @p roll, q · (0, 0, sin h,
/// cos h) at h = -roll / 2.
public float4 rolledFacing(float4 q, float roll)
{
    float h = roll * -0.5;
    float s = sin(h), c = cos(h);
    return float4(c * q.x + s * q.y, c * q.y - s * q.x, c * q.z + s * q.w, c * q.w - s * q.z);
}

/// The quad's frame at record @p v: its own facing or the view's (appearance::particleOwnFacing),
/// turned by its roll.
public float4 facing(VertexIn v)
{
    return rolledFacing(appearance::particleOwnFacing() > 0.0 ? v.texcoord8() : scene::billboardFacing(), v.texcoord9().w);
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
/// turned offset by appearance::particleNormalBend over one more than its length.
public float3 bentNormal(float4 q, float2 l)
{
    float a = q.w * l.x - q.z * l.y, b = q.z * l.x + q.w * l.y;
    float c = q.x * l.y - q.y * l.x, e = q.x * l.x + q.y * l.y;
    float3 r = float3(((c * q.y - b * q.z) + e * q.x) + a * q.w, ((a * q.z - c * q.x) + e * q.y) + b * q.w,
                      ((b * q.x - a * q.y) + e * q.z) + c * q.w);
    float3 z = float3((q.x * q.z + q.w * q.y) * 2.0, (q.y * q.z - q.w * q.x) * 2.0, 1.0 - (q.x * q.x + q.y * q.y) * 2.0);
    float k = (1.0 / (sqrt((r.x * r.x + r.y * r.y) + r.z * r.z) + 1.0)) * appearance::particleNormalBend();
    return normalize(float3(k * r.x + z.x, k * r.y + z.y, k * r.z + z.z));
}

/// A billboard's corner: the quad's frame, the corner's point in the object's space, moved by
/// the alignment (appearance::particleAlignment) in half sizes, and its bent normal.
public struct Billboard
{
    public float4 facing;
    public float3 corner;
    public float3 normal;
};

public Billboard billboard(VertexIn v)
{
    float4 pos = v.position();
    float2 align = appearance::particleAlignment();
    Billboard b;
    b.facing = facing(v);
    b.corner = placeCorner(b.facing, v.texcoord9().xyz, float2(align.x * pos.z + pos.x, align.y * pos.w + pos.y));
    b.normal = bentNormal(b.facing, pos.xy);
    return b;
}

/// The corner's normal @p n in view space through @p normalMatrix, or the view's z where the
/// particle faces the world's up (appearance::particleNormalUp).
public float3 viewNormal(float3x3 normalMatrix, float3 n)
{
    float3 viewN = normalize(mul(normalMatrix, n));
    if (appearance::particleNormalUp() > 0.5)
    {
        float4x4 view = scene::view();
        viewN = normalize(float3(view[0].z, view[1].z, view[2].z));
    }
    return viewN;
}

/// The record's screen point (TEXCOORD11) over clip point @p clip's w, y negated.
public float4 screenPoint(VertexIn v, float4 clip)
{
    float4 screen = v.texcoord11();
    return float4(screen.x / clip.w, -screen.y / clip.w, 0.0, 0.0);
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

/// The frame @p q's x: the quad's tangent, which the G-buffer programs pass on (V4, fork V).
public float3 frameX(float4 q)
{
    return float3(1.0 - (q.y * q.y + q.z * q.z) * 2.0, (q.x * q.y + q.w * q.z) * 2.0, (q.x * q.z - q.w * q.y) * 2.0);
}

/// The lit forms' light (TEXCOORD4..6): where the particle is lit (appearance::particleLit), the
/// frame's lights at its centre (TEXCOORD9) on the vertex's normal @p viewNormal, in front and
/// through it, under the dimming lights where @p Dimmed; else the light in front whole and none
/// through. Then the froxel fog to the vertex.
public void passLight<let Dimmed : bool>(VertexIn v, float4 viewPos, float4 clip, float3 viewNormal, inout Interpolants o)
{
    float4 front = float4(1.0, 1.0, 1.0, 1.0);
    float3 back = float3(0.0, 0.0, 0.0);
    [branch]
    if (appearance::particleLit() > 0.5)
    {
        vertexlight::Lighting l = vertexlight::particleLighting<Dimmed>(v.texcoord9().xyz, viewNormal);
        front = l.front;
        back = l.back;
    }
    o.setTexcoord4(front);
    o.setTexcoord5(vertexlight::froxelFog(viewPos, clip));
    o.setTexcoord6(float4(back, 0.0));
}
} // namespace diablo4::particle
