// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The sea hag's hair (`seahag_hair_pbr_vertexAnimation`): the monsters' hair, its
// colours the dye's bytes alone, its strands along a flow map; cut by the clip volume.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The strands' colour from root through middle to tip, blended in the dye's bytes.
float3 seahagHairColor(float grad)
{
    float3 rootMid = lerp(hairDyeBytes(8u, 0u), hairDyeBytes(8u, 2u), heroSmooth01(saturate(grad * 2.0)));
    return ((hairDyeBytes(8u, 1u) - rootMid) * 0.00392156886) * heroSmooth01(saturate((grad - 0.5) * 2.0)) +
           rootMid * 0.00392156886;
}

/// As `monster_hair`, the normal in TEXCOORD12's zw, blood on texture 161; no death
/// darkening; the coverage clipped and brightened, the strands' flow in TEXCOORD14's zw.
public struct SeahagHair<V : IClipVolume> : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 nbRaw = d4Sample(normal, i.texcoord12().zw).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);

        float ao = d4Sample(ao, i.texcoord11().xy).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float blood = d4ActorBlood(tex161, obj, mat(BloodinessBias), mat(BloodColor).w);
        // The rim glow's weight on the override colour, as `monster_hair` orders it.
        float3 nvn = normalize(nv);
        float height = d4BoundsHeight(obj);
        float facing = exp2(log2(saturate(dot(nvn, float3(0.0, 0.89442718, -0.44721359)))) * 0.600000024);
        float rim = exp2(log2(max(facing * 0.400000006 * height * exp2(log2(1.0 - abs(nvn.z))), 1.1920929e-07)) * 1.5);
        float overWeight = (((rim * 5.0 + height * height * 0.100000001) * 0.00392156886) *
                            float(asuint(gActor[61].z) >> 24)) *
                           max(d4ActorSurfaceState().w + 0.150000006, 0.0);

        float4 albedoMap = d4Sample(albedo, uv0);
        float3 color = lerp(albedoMap.xyz * seahagHairColor(d4Sample(tex96, uv0).x), mat(BloodColor).xyz, blood);
        color = lerp(color, d4ActorOverrideColor().xyz, overWeight);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * flashMix) + color;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = lerp((1.0 - wet * 0.649999976) * color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(v, normalize(g))) * mat(ChrHighlightFresnelPower));

        D4ActorHair h;
        h.surface.albedo = mad(0.25, highlight, color);
        h.surface.roughness = lerp(lerp(hairRoughness(0.0), 0.100000001, blood) * (1.0 - wet * 0.600000024), 0.800000012, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(hairFrostBend(nbRaw, nb, zb, obj, frost), tbn);
        h.surface.emission = 0.0;
        h.surface.visible = true;
        float coverage = V.apply(albedoMap.w * i.color0().x, i) * saturate(abs(dot(vd, g)) * 10.0);
        h.surface.alpha = hairDither(coverage * mat(AlphaBrightnessGlobal), i.position().xy);
        h.strand = NpcHairUv2.strand(hairStrandWeights(i.texcoord11().zw, i.texcoord14().zw), normalize(h.surface.viewNormal), t,
                                     bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = mat(HairHighlightShift) * 0.104719996;
        return h;
    }
};
