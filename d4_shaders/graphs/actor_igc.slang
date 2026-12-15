// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The in-game cinematics' characters (`IGC_opaque_pbr`, its `_FullPrecision`, `_erode`
// and `_rbd_vat`, and `IGC_doublesided_pbr`): the hero's detail sets and dyes, a
// procedural blood that flows down the UV's v, the NPCs' vertex colour and death
// darkening; no frost, no rim glow.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The procedural blood's normal map (its flow map is 12; 45 masks the normal map 49).
#ifdef D4_VK_BINDINGS
#define D4_IGC_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_IGC_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex52
#define D4_T_tex52 t0
#endif
D4_IGC_ROLE(52)

/// An IGC program's UV sets.
public struct IgcPbrUvs
{
    /// Metal (xy), the masked normal map (zw).
    public float4 a;
    /// Albedo (xy, also the blood's flow), AO (zw).
    public float4 b;
    /// The normal map (xy), the first detail set (zw).
    public float4 c;
    /// The second and third detail sets.
    public float4 d;
    public float2 dyeMask;
    public float2 distortion;
    /// The normal map's mask (45).
    public float2 normalMask;
    /// `_erode`'s map (87).
    public float2 erode;
};

/// Where an IGC program's UV sets sit.
public interface IIgcPbrLayout
{
    static IgcPbrUvs uvs(D4Interpolants i);
}

/// The base maps in four sets, the dye mask and the distortion after them, the normal
/// map's mask last.
IgcPbrUvs igcPbrUvs(float4 a, float4 b, float4 c, float4 d, float4 e, float4 f)
{
    IgcPbrUvs u = (IgcPbrUvs)0;
    u.a = a;
    u.b = b;
    u.c = c;
    u.d = d;
    u.dyeMask = e.xy;
    u.distortion = e.zw;
    u.normalMask = f.xy;
    return u;
}

/// From TEXCOORD12.
public struct IgcPbrSets12 : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(D4Interpolants i)
    {
        return igcPbrUvs(i.texcoord12(), i.texcoord13(), i.texcoord14(), i.texcoord15(), i.texcoord16(), i.texcoord17());
    }
};

/// `_rbd_vat`: from TEXCOORD14, after the vertex animation's.
public struct IgcPbrSets14 : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(D4Interpolants i)
    {
        return igcPbrUvs(i.texcoord14(), i.texcoord15(), i.texcoord16(), i.texcoord17(), i.texcoord18(), i.texcoord19());
    }
};

/// `_erode`: the erode map takes the distortion's place, which moves to 17 before the mask.
public struct IgcPbrSetsErode : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(D4Interpolants i)
    {
        IgcPbrUvs u = IgcPbrSets12.uvs(i);
        u.erode = i.texcoord16().zw;
        u.distortion = i.texcoord17().xy;
        u.normalMask = i.texcoord17().zw;
        return u;
    }
};

/// The normal the surface writes, from the tangent-space one.
public interface IIgcPbrNormal
{
    static float3 apply(float3 n, float3x3 tbn);
}

public struct IgcPbrNormal : IIgcPbrNormal
{
    public static float3 apply(float3 n, float3x3 tbn) { return mul(n, tbn); }
};

/// `IGC_opaque_pbr_FullPrecision`: the tilt scaled by IGCOverallNormalIntensity.
public struct IgcPbrNormalScaled : IIgcPbrNormal
{
    public static float3 apply(float3 n, float3x3 tbn)
    {
        float k = mat(IGCOverallNormalIntensity);
        return mul(float3(k * n.x, k * n.y, k * (n.z - 1.0) + 1.0), tbn);
    }
};

/// What the pixel's coverage is, and any change it makes to the albedo.
public interface IIgcPbrCoverage
{
    static void apply(inout D4ActorSurface s, float albedoAlpha, IgcPbrUvs uv, float3 vd, D4Interpolants i);
}

/// The vertex fade on the second colour; the alpha test on the albedo's alpha.
public struct IgcPbrFade : IIgcPbrCoverage
{
    public static void apply(inout D4ActorSurface s, float albedoAlpha, IgcPbrUvs uv, float3 vd, D4Interpolants i)
    {
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoAlpha;
    }
};

/// `_erode`: the erode map's edge, against IGCScalarFrame, greys the albedo and wears
/// the alpha away (the pass keeps what stays at or under its reference).
public struct IgcPbrErode : IIgcPbrCoverage
{
    public static void apply(inout D4ActorSurface s, float albedoAlpha, IgcPbrUvs uv, float3 vd, D4Interpolants i)
    {
        float2 erode = d4Sample(tex87, uv.erode).xy;
        float edge = clamp(1.0 - erode.x / clamp(mat(IGCScalarFrame), 0.00999999978, 1.10000002), 0.0, 1.0) *
                     (1.0 - erode.y);
        s.albedo = (saturate(d4LumaRec709(s.albedo)) - s.albedo) * (edge * 20.0) + s.albedo;
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = (1.0 - albedoAlpha) + edge;
    }
};

/// `IGC_doublesided_pbr`: no vertex fade; the alpha, faded where the surface turns
/// edge-on, dithered as the hair's strands.
public struct IgcPbrEdgeDither : IIgcPbrCoverage
{
    public static void apply(inout D4ActorSurface s, float albedoAlpha, IgcPbrUvs uv, float3 vd, D4Interpolants i)
    {
        s.visible = true;
        s.alpha = hairDither((saturate(abs(dot(vd, i.viewNormal())) * 10.0) * albedoAlpha) * mat(AlphaBrightnessGlobal),
                             i.position().xy);
    }
};

/// An IGC program's normals: the detail one, the blood's over it, and the hit flash's
/// fresnel by the latter.
public struct IgcPbrNormals
{
    public float3 n, blood;
    public float3x3 tbn;
    public float3 vd;
    /// Where the blood (or the masked map) covers.
    public float cover;
    public float dyeMask;
    /// The dye mask channel's detail set, one-hot.
    public float d1, d2, d3;
    public float flash;
};

/// Detail normals by the dye mask's channel, then the procedural blood (or a masked
/// normal map).
public IgcPbrNormals igcPbrNormals(IgcPbrUvs uv, D4Interpolants i)
{
    float3 g = i.viewNormal();
    float4 t = i.viewTangent();

    // The procedural blood: the flow map read twice down v, distorted, to a contrast.
    float2 d = d4SampleWith(tex105, uvNoiseSampler, uv.distortion).xy * 2.0 - 1.0;
    float2 dist = float2(mat(UVDistortion1UStrength), mat(UVDistortion1VStrength)) * d *
                  mat(UVDistortionGlobalStrength) * d4ActorUvClock();
    float flowV = uv.b.y - mat(IGCBloodFlowSpeed) * d4Time();
    float flowA = d4Sample(tex12, dist + float2(uv.b.x * 5.0, flowV * 3.4000001)).x;
    float flowB = d4Sample(tex12, dist + float2(uv.b.x * 0.75, flowV * 0.51000005)).x;
    float flow = clamp(exp2(log2(flowB) * mat(Contrast)) * exp2(log2(flowA) * mat(Contrast)), -0.0500000007, 1.0);
    float bloody = mat(IGCBloody) - 1.0;
    float over = saturate(flow + bloody) - bloody;
    float bloodAmount = saturate(over > -bloody ? over * 1.29999995 : 0.0);
    float2 nf = d4Sample(tex52, float2(dist.x + uv.b.x * 10.0, flowV * 5.0 + dist.y)).xy * 2.0 - 1.0;
    float flow2 = flow * flow;
    float3 bloodN = float3(clamp(nf.x * flow2 * mat(IGCNormalIntensity), -1.0, 1.0),
                           clamp(nf.y * flow2 * mat(IGCNormalIntensity), -1.0, 1.0),
                           sqrt(max(1.0 - nf.x * nf.x - nf.y * nf.y, 0.0)));
    float normalMask = d4Sample(tex45, uv.normalMask).x;
    float2 nm = d4Sample(tex49, uv.a.zw).xy * 2.0 - 1.0;
    float3 maskedN = float3(nm.x * normalMask * mat(IGCNormalIntensity), nm.y * normalMask * mat(IGCNormalIntensity),
                            sqrt(max(1.0 - nm.x * nm.x - nm.y * nm.y, 0.0)) * normalMask);

    // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
    float dyeMask = d4Sample(tex54, uv.dyeMask).x;
    uint set = uint(d4DetailSetOfChannel(d4DyeChannel(dyeMask)));
    float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

    // Normal: the base map, then each detail set's map laid over it.
    float2 n1 = d4Sample(tex212, uv.c.zw).xy * 2.0 - 1.0;
    float2 n2 = d4Sample(tex213, uv.d.xy).xy * 2.0 - 1.0;
    float2 n3 = d4Sample(tex214, uv.d.zw).xy * 2.0 - 1.0;
    float2 nb = d4Sample(normal, uv.c.xy).xy * 2.0 - 1.0;
    float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
    float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
    float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
    float k1 = d1 * mat(NormalIntensityDetailMap1);
    float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
    float ra = rsqrt(dot(a, a));
    float za = ra * a.z;
    float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
    float k2 = d2 * mat(NormalIntensityDetailMap2);
    float3 b = float3((a.x * z2) * ra + k2 * n2.x * za, (a.y * z2) * ra + k2 * n2.y * za, za * z2);
    float rb = rsqrt(dot(b, b));
    float zb2 = rb * b.z;
    float k3 = mat(NormalIntensityDetailMap3) * d3;
    float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
    float3 n = rsqrt(dot(c, c)) * c;
    // Where the blood runs, its normal over the detail; else the masked map's added.
    float3 nBlood = n + (mat(IGCProceduralBlood) > 0.5 ? bloodAmount * (bloodN - n) : maskedN);
    float bloodCover = mat(IGCProceduralBlood) > 0.5 ? bloodAmount : normalMask;

    float3 bitangent = cross(g, t.xyz) * t.w;
    IgcPbrNormals o;
    o.n = n;
    o.blood = nBlood;
    o.tbn = float3x3(t.xyz, bitangent, g);
    float3 nv = mul(nBlood, o.tbn);
    o.vd = normalize(-i.viewPosition());
    o.cover = bloodCover;
    o.dyeMask = dyeMask;
    o.d1 = d1;
    o.d2 = d2;
    o.d3 = d3;

    // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
    float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
    float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
    o.flash = saturate(exp2(log2(abs(dot(o.vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
    return o;
}

/// Detail normals by the dye mask's channel, the procedural blood (or a masked normal
/// map), dyes, character fresnel, wetness, the hit flash, the vertex colour, the death
/// darkening and the highlight.
public struct IgcPbr<L : IIgcPbrLayout, N : IIgcPbrNormal, C : IIgcPbrCoverage> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        IgcPbrUvs uv = L.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        IgcPbrNormals nn = igcPbrNormals(uv, i);
        float3x3 tbn = nn.tbn;
        float3 nBlood = nn.blood, vd = nn.vd;
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(mul(nn.n, tbn)));
        float flash = nn.flash, dyeMask = nn.dyeMask, bloodCover = nn.cover;
        float d1 = nn.d1, d2 = nn.d2, d3 = nn.d3;

        // The dye: as the hero's.
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float4 albedoMap = d4Sample(albedo, uv.b.xy);
        float3 dyed = albedoMap.xyz;
        float dyedRough = rough;
        uint channel = (dyeMask <= 0.0 || !d4DyesOn()) ? 0u : (uint(dyeMask * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }
        float roughDetail = saturate((((d4Sample(tex218, uv.c.zw).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uv.d.xy).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uv.d.zw).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     dyedRough);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(dyed * chrFresnel * mat(CharacterFresnelToggle) + dyed);
        // The blood's dark red.
        color = float3(color.x + (0.0511219986 - color.x) * bloodCover, color.y - color.y * bloodCover,
                       color.z - color.z * bloodCover);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? 0.0 : d4Sample(metal, uv.a.xy).x;
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = color * wetDarken;

        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        // Held off by row 59's x, as the hair's.
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(roughDetail, 0.100000001, bloodCover) * (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = d4Sample(ao, uv.b.zw).x;
        s.viewNormal = N.apply(nBlood, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4Sample(tex86, uvEm).x + proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);
        C.apply(s, albedoMap.w, uv, vd, i);
        return s;
    }
};
