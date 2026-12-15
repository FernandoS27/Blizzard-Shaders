// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_POP_torch_cloth_opaque_pbr`: the IGC character without the procedural blood, a
// fire mask (45) wobbled by a distortion map (107) burning where the dye mask is set.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The IGC detail normals without blood: the base map, then each detail set's map laid
/// over it, by the one-hot set weights @p d.
public float3 igcDetailNormal(float2 uvBase, float2 uv1, float2 uv2, float2 uv3, float3 d)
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
    float zb2 = b.z * rb;
    float k3 = mat(NormalIntensityDetailMap3) * d.z;
    float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
    return c * rsqrt(dot(c, c));
}

/// The dye mask's detail set, one-hot (CBAppearance 14..15).
public float3 igcDetailSets(float dyeMask)
{
    uint set = uint(d4DetailSetOfChannel(d4DyeChannel(dyeMask)));
    return float3(set == 1u ? 1.0 : 0.0, set == 2u ? 1.0 : 0.0, set == 3u ? 1.0 : 0.0);
}

/// The hit flash's fresnel, the mapped normal @p nv leaning the geometric one by the
/// influence.
public float igcFlashFresnel(float3 nv, float3 g, float3 vd)
{
    float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
    float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
    return saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
}

/// Metal and AO in TEXCOORD12, albedo and normal in 13, the detail sets in 14 and 15.xy,
/// the dye mask in 15.zw, the distortion and the fire in 16.
public struct IgcTorchCloth : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(), tc15 = i.texcoord15(),
               tc16 = i.texcoord16();
        float3 d = igcDetailSets(d4Sample(tex54, tc15.zw).x);
        float3 n = igcDetailNormal(tc13.zw, tc14.xy, tc14.zw, tc15.xy, d);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3 nv = mul(n, float3x3(t.xyz, bitangent, g));
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float flash = igcFlashFresnel(nv, g, vd);
        float nDotV = dot(v, normalize(nv));

        // The dye: as the hero's.
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float dyeMask = d4Sample(tex54, tc15.zw).x;
        float rough = d4Sample(roughness, uv0.xy).x;
        float4 albedoMap = d4Sample(albedo, tc13.xy);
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
        float roughDetail = saturate((((d4Sample(tex218, tc14.xy).x * 2.0 - 1.0) * d.x) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, tc14.zw).x * 2.0 - 1.0) * d.y) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, tc15.xy).x * 2.0 - 1.0) * d.z) * mat(RoughnessIntensityDetailMap3) +
                                     dyedRough);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(dyed * chrFresnel * mat(CharacterFresnelToggle) + dyed);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? 0.0 : d4Sample(metal, tc12.xy).x;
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
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(gActor[59].x * 10000.0)));
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float3 lit = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        float glow = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4Sample(tex86, uvEm).x + proximity * flashBoosted) /
                     d4Exposure(tex151, exposureSampler);

        // The fire: its mask, wobbled, to the fifth lifted; it burns orange where the dye
        // mask is, by the emissive multiplier.
        float2 wobble = clamp(d4Sample(tex107, tc16.xy).xy, 0.0, 1.0);
        float fire = d4Sample(tex45, (tc16.zw + -0.400000006) + wobble * 0.800000012).x;
        fire = exp2(log2(fire) * 5.0) * 5.0 + fire;
        float occlusion = d4Sample(ao, tc12.zw).x;
        float glowFire = (fire * 20.0) * glow;
        float burn = (mat(EmissiveMultiplier) * dyeMask) *
                     ((clamp(mat(EmissiveMultiplier), 0.0, 1.0) * fire) * occlusion + glowFire);

        D4ActorSurface s;
        s.albedo = lerp(lit, float3(dyeMask * 1.39999998, dyeMask * 0.349999994, dyeMask * 0.0350000001),
                        clamp(burn, 0.0, 1.0));
        s.roughness = roughDetail * (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = occlusion;
        s.viewNormal = nv;
        s.emission = burn + glowFire;
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
