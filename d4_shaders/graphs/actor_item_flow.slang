// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_emissiveFlow` and its alpha test: the item surface with its emissive
// colour map dragged along a flow map and its mask pushed by a distortion map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The base maps from TEXCOORD9, the opacity mask on TEXCOORD8; the flow map and the
/// emissive fresnel map in 13, the distortion and the colour map in 14.
public struct ItemLayoutFlow : IItemLayout
{
    public static ItemUvs uvs(D4Interpolants i)
    {
        return itemUvs(i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord8().xy,
                       i.texcoord13().zw, i.texcoord14().zw);
    }
};

/// ItemOpaque but for the emission: the mask at the first UV set pushed by the
/// distortion, the inverse a switch, and the colour map in two flow phases crossfaded.
public struct ItemEmissiveFlowing<O : IItemOpacity, S : IItemShading> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        ItemUvs uv = ItemLayoutFlow.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uv.mask).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        float2 n1 = d4Sample(tex212, uv.detail1).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uv.detail2).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uv.detail3).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((ra * z2) * a.x + k2 * n2.x * za, (ra * z2) * a.y + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        float2 push = (d4Sample(tex106, i.texcoord14().xy).xy * 2.0 - 1.0) * mat(EmissiveDistortion);
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = d4Sample(tex86, push + uv0).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (saturate(ceil(mat(FresnelInverseEmissive))) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float mask = mat(UseSharpen) > 0.5 ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + emMask) / (sharpen * 2.0))
                                           : emMask;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? itemFlowColor(uv.emissiveColor, i.texcoord13().xy)
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float highlightFresnel = exp2(log2(1.0 - gDotV) * hf.y);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float3 nfin = normalize(nv);
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float4 over = d4ActorOverrideColor();

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float emission = ((((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                               (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                           glow) +
                          proximity * flashBoosted +
                          d4LumaRec709(d4HighlightColor()) * highlightFresnel) /
                         d4Exposure(tex151, exposureSampler);
        float3 lit = ((((tinted - color) + (flashColor - tinted) * flashMix) * proximity) + color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        float roughDetail = saturate((((d4Sample(tex218, uv.detail1).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uv.detail2).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uv.detail3).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     d4Sample(roughness, uv0).x);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));

        D4ActorSurface s;
        s.metal = saturate(metalness * 1.20000005);
        s.albedo = S.albedo(lerp(lit, float3(0.5, 0.00999999978, 0.00999999978), pvp), vd, nfin, s.metal, i);
        s.roughness = lerp(roughDetail, 0.100000001, blood) * (wet * (metalness * 0.180000007 - 0.600000024) + 1.0);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = S.emission(emission, rim2);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};

/// The colour map dragged along the flow map in two phases half a period apart, crossfaded.
float3 itemFlowColor(float2 uv, float2 uvFlow)
{
    float phase = mat(FlowSpeed) * 3.0 * d4Time();
    float a = frac(phase), b = frac(phase + 0.5);
    float2 flow = (d4Sample(tex88, uvFlow).xy * 2.0 - 1.0) * (mat(FlowPower) * -3.0);
    float3 ca = d4Sample(tex11, float2(a * flow.x + uv.x, a * flow.y + uv.y)).xyz;
    float3 cb = d4Sample(tex11, float2(b * flow.x + uv.x, b * flow.y + uv.y)).xyz;
    return lerp(ca, cb, abs((a - 0.5) * 2.0));
}
