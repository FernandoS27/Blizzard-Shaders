// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_LSC3130_opaque_subsurface_pbr_doubleSided`: the IGC character without dye or
// blood, cut away by the props' dissolve (a map and a direction) with its coloured,
// glowing edge, and translucent where the subsurface mask is set.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// igcDetailNormal with the third layer's scale taken before the second normalization's.
float3 igcDetailNormalLate(float2 uvBase, float2 uv1, float2 uv2, float2 uv3, float3 d)
{
    float2 n1 = d4Sample(tex212, uv1).xy * 2.0 - 1.0;
    float2 n2 = d4Sample(tex213, uv2).xy * 2.0 - 1.0;
    float2 n3 = d4Sample(tex214, uv3).xy * 2.0 - 1.0;
    float2 nb = d4Sample(normal, uvBase).xy * 2.0 - 1.0;
    float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d.x + 1.0;
    float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
    float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d.y + 1.0;
    float k1 = d.x * mat(NormalIntensityDetailMap1);
    float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
    float ra = rsqrt(dot(a, a));
    float za = ra * a.z;
    float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d.z + 1.0;
    float k2 = d.y * mat(NormalIntensityDetailMap2);
    float3 b = float3((ra * z2) * a.x + k2 * n2.x * za, (ra * z2) * a.y + k2 * n2.y * za, za * z2);
    float rb = rsqrt(dot(b, b));
    float zb2 = rb * b.z;
    float k3 = mat(NormalIntensityDetailMap3) * d.z;
    float3 c = float3((b.x * z3) * rb + k3 * n3.x * zb2, (b.y * z3) * rb + k3 * n3.y * zb2, zb2 * z3);
    return c * rsqrt(dot(c, c));
}

/// The colour map (TEXCOORD18.zw) at the translucency map's strength (18.xy), kept
/// above a floor, where the subsurface mask (14.zw) is set.
public struct IgcLsc3130Translucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float4 uv = i.texcoord18();
        float t = saturate(max(d4Sample(tex104, uv.xy).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv.zw).rgb * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord14().zw).x > 0.5; }
};

/// Metal and albedo in TEXCOORD13, AO and the subsurface mask in 14, the dissolve map and
/// the normal in 15, the detail sets in 16 and 17.xy, the dye mask in 17.zw, the
/// translucency in 18 and the alpha map in 19; roughness and the emissive on 9 and 10.
public struct IgcLsc3130Dissolve : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 uv0 = float4(i.texcoord9().xy, i.texcoord10().xy);
        float4 tc13 = i.texcoord13(), tc14 = i.texcoord14(), tc15 = i.texcoord15(), tc16 = i.texcoord16(),
               tc17 = i.texcoord17();
        float3 d = igcDetailSets(d4Sample(tex54, tc17.zw).x);
        float3 n = igcDetailNormalLate(tc15.zw, tc16.xy, tc16.zw, tc17.xy, d);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3 nv = mul(n, float3x3(t.xyz, bitangent, g));
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float flash = igcFlashFresnel(nv, g, vd);

        // The dissolve and its edge: the edge's colour (flat, or along a gradient)
        // fades into the albedo, and its glow adds to the emissive mask.
        D4Dissolve dis = d4Dissolve(i, tc15.xy);
        float keep = dis.value < dis.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (dis.progress - dis.value));
        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float3 gradient = d4SampleWith(tex89, gradientSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        float3 edgeColor = mat(DissolveEdgeColorMode) == 1.0 ? gradient : mat(AlphaDissolveEdgeColor).xyz;
        float4 albedoMap = d4Sample(albedo, tc13.zw);
        float3 color = edgeOn ? lerp(edgeColor, albedoMap.xyz, edge) : albedoMap.xyz;

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalness = d4Sample(metal, tc13.xy).x;
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        color = color * wetDarken;

        float rough = saturate((((d4Sample(tex218, tc16.xy).x * 2.0 - 1.0) * d.x) * mat(RoughnessIntensityDetailMap1) +
                                ((d4Sample(tex219, tc16.zw).x * 2.0 - 1.0) * d.y) * mat(RoughnessIntensityDetailMap2)) +
                               ((d4Sample(tex220, tc17.xy).x * 2.0 - 1.0) * d.z) * mat(RoughnessIntensityDetailMap3) +
                               d4Sample(roughness, uv0.xy).x);
        float dither = i.color1().x >= d4DitherThreshold(i.position().xy) ? 1.0 : 0.0;
        float shown = dither * keep;

        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float mask = d4Sample(tex86, uvEm).x;
        float glow = edgeOn ? mask + mat(DissolveEmissiveIntensity) * (1.0 - edge) : mask;
        glow = mat(ExposureCompensationEnabled) > 0.5 ? d4Unexposed(glow) : glow;

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = rough * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = d4Sample(ao, tc14.xy).x;
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         glow * shown + proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = dither > 0.0;
        s.alpha = (shown * keep) * lerp(1.0, d4Sample(tex108, i.texcoord19().xy).x, mat(EnvColorTextureAlphaInfluence));
        return s;
    }
};
