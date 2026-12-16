// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_gbuff_va_soft_doublesided`: va_sub's surface on a soft body with no
// tangent. Its frame is the vertex normal, the up axis and their cross; the
// vertex colour darkens the occlusion; COLOR1 carries the dither's fade.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvPropVaSoft : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        Surface s = env::vaSubSurface(i, uv01.zw, uv23.xy, uv45.xy, uv23.zw, uv45.zw, uv67.zw, uv01.xy, uv67.xy);
        float3 n = s.normal, v = i.viewNormal();
        float w = i.viewTangent().w;
        s.normal = float3(n.z * v.x - w * v.z * n.x, n.z * v.y + n.y, n.z * v.z + v.x * w * n.x);
        s.roughness = mat(RoughnessIntensityMulitplyer) * s.roughness;
        s.metal = gbuffer::encodeMetalOver(s.metal, mat(SpecularReflectance));
        s.ao = mat(EnableAppearanceVAO) > 0.5 ? min(s.ao, i.color0().x) : s.ao;
        s.coverage = fadeKept(i) ? 1.0 : 0.0;
        return s;
    }
};
