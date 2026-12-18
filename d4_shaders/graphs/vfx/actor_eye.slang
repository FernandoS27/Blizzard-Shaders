// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' and heroes' eyes drawn forward (V5 round 5, fork Y): fronts on
// graphs/vfx/actor_transparent.slang's VfxActorTransparent, and the IGC subsurface's surface
// (graphs/actor/igc/subsurface.slang) on a graph whose light takes its specular level.

#include "prelude.slangh"
__include "graphs/actor/igc/subsurface";
__include "graphs/vfx/actor_transparent_folded";

/// The cinematic eye's iris and its mask, read over the world's y and z [inferred].
public property Texture2D<float4> eyeIrisMap { get { return emissiveMaskMap; } }
public property Texture2D<float4> eyeIrisMask { get { return tex12; } }

/// Where `igc_pfv_3110_vani_eye`'s maps read the mesh's UVs: the albedo at none, the metal and the
/// occlusion's own set (TEXCOORD7), the occlusion's second and third sets (TEXCOORD8), the normal
/// and the world dye's mask (TEXCOORD9), the roughness (TEXCOORD10).
public struct VfxLitEyeVaniUvs : IVfxLitEnvUvs
{
    public static env::OwnUvs uvs(Interpolants i)
    {
        env::OwnUvs u;
        u.maps.albedo = float2(0.0, 0.0);
        split(i.texcoord7(), u.metal, u.ao);
        split(i.texcoord8(), u.maps.aoSecond, u.maps.aoThird);
        split(i.texcoord9(), u.normal, u.maps.dyeMask);
        u.roughness = i.texcoord10().xy;
        return u;
    }
};

/// `igc_pfv_3110_vani_eye`: the albedo's one texel world-dyed, under the iris (ViewspaceUV's
/// tiling and offsets over the world's y and z) by its mask, tinted toward IGC Color Tint by IGC
/// Color Multiplier Strength and brightened by Reflection Brightness; the env shaders' standard
/// maps. The mask, by Mask Contrast, glows (IGC Emissive Multiplier) and weighs the alpha.
public struct VfxLitFrontEyeVani : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        env::OwnUvs uv = VfxLitEyeVaniUvs.uvs(i);
        float4 base;
        float3 dyed = vfxLitEnvColor(i, uv, base);
        float3 world = worldPosition(i);
        float2 irisUv = float2((1.0 - mat(ViewspaceUVTiling) * world.y) - mat(ViewspaceUVOffsetU),
                               (1.0 - mat(ViewspaceUVTiling) * world.z) - mat(ViewspaceUVOffsetV));
        float3 iris = sampleMap(eyeIrisMap, irisUv).rgb;
        float mask = sampleMap(eyeIrisMask, irisUv).x;
        float glow = saturate(mat(MaskContrast) * mask);
        float3 tint = lerp(1.0, mat(IGCColorTint).rgb, mat(IGCColorMultiplierStrength));
        float3 color = mask * iris * dyed * tint * mat(ReflectionBrightness);
        VfxLitSurface s = vfxLitEnvSurface(i, uv, color, mat(AlphaBrightnessGlobal) * base.a * glow);
        s.emission = s.albedo * (glow * mat(IGCEmissiveMultiplier));
        return s;
    }
};

/// Where `Hero_Eye_WetPool`'s normal map reads the mesh's UV (TEXCOORD7).
public struct VfxLitWetPoolUvs
{
    [ForceInline] public static float2 normal(Interpolants i) { return i.texcoord7().xy; }
};

/// A normal map's texel @p t as a tangent normal halfway to flat: its xy (2t - 1) / 2, as the
/// game's compiler folded them.
float3 vfxLitHalfNormal(float2 t)
{
    float z = normalZ(toSigned(t));
    return float3(t.x - 0.5, t.y - 0.5, (z - 1.0) * 0.5 + 1.0);
}

/// `Hero_Eye_WetPool`: the eye's wet film, dithered out by the vertex fade: Hero_Wetness_Color on
/// its normal map's half tilt, a dielectric of Roughness 0 with no occlusion, opaque.
public struct VfxLitFrontWetPool : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float2 t = sampleMap(normal, VfxLitWetPoolUvs.normal(i)).xy;
        if (!fadeKept(i))
            discard;
        VfxLitSurface s;
        s.albedo = saturate(mat(HeroWetnessColor).rgb);
        s.normal = tangentToView(vfxLitHalfNormal(t), i);
        s.roughness = 0.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = 0.0;
        s.alpha = 1.0;
        return s;
    }
};

/// VfxLitDimmed on a wet film: Roughness 0, Specular Reflectance wetlight::kReflectance, no
/// emission (wetlight::shadeDimmed).
public struct VfxLitDimmedWet : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px =
            actorlight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness, wetlight::kReflectance);
        return wetlight::shadeDimmed(px, s.albedo, passSampler3, vfxLitFalloffEpsilon());
    }
};

/// A lit transparent front that also gives the light its specular level.
public interface IVfxLitSpecularFront
{
    static VfxLitSurface surface(Interpolants i, out float specular);
}

/// A light that takes the front's specular level.
public interface IVfxLitSpecularLight
{
    static float3 shade(VfxLitSurface s, float specular, float3 P, float3 N);
}

/// graphs/vfx/actor_transparent_env.slang's VfxActorTransparentUnfogged for a front whose
/// specular level its light takes.
public struct VfxActorTransparentSpecularUnfogged<S : IVfxLitSpecularFront, F : IVfxLitFacing,
                                                 L : IVfxLitSpecularLight> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float specular;
        VfxLitSurface s = S.surface(i, specular);
        float3 P = i.viewPosition();
        return float4(L.shade(s, specular, P, F.turn(normalize(s.normal), i)), s.alpha);
    }
};

/// VfxLitOccludedReflectance with the front's specular level, saturated, as the reflectance.
public struct VfxLitOccludedSpecular : IVfxLitSpecularLight
{
    public static float3 shade(VfxLitSurface s, float specular, float3 P, float3 N)
    {
        pixellight::Pixel px =
            actorlight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness, saturate(specular));
        return actorlight::shade(px, s.ao, s.emission, passSampler3);
    }
};

/// The IGC subsurface's three scalar layers (graphs/actor/igc/subsurface.slang's IgcSubsurface)
/// at one UV, read with one sampler: each map, on its own turned, moved and scaled UV, steps on
/// past its frame; the first, by the material's choice, also ramps; their remaps weigh the blood
/// colour, and their normal maps bend the surface's, each over the last.
public struct VfxLitIgcScalarLayers
{
    public float2 uv1, uv2, uv3;
    public float step2, step3, cover1;
    /// How much of IGC_Blood_Color_1 the albedo takes, and where the layers cover.
    public float bloodMix, cover;

    [ForceInline] public __init(float2 uvScalar, SamplerState layerSampler)
    {
        uv1 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX), mat(IGCUVPositionY)),
                          float2(mat(IGCUVScaleX), mat(IGCUVScaleY)), mat(IGCUVRotate));
        uv2 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX2), mat(IGCUVPositionY2)),
                          float2(mat(IGCUVScaleX2), mat(IGCUVScaleY2)), mat(IGCUVRotate2));
        uv3 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX3), mat(IGCUVPositionY3)),
                          float2(mat(IGCUVScaleX3), mat(IGCUVScaleY3)), mat(IGCUVRotate3));
        float scalar1 = sampleMapWith(actor::scalarNoise1Map, layerSampler, uv1).x;
        float scalar2 = sampleMapWith(actor::scalarNoise2Map, layerSampler, uv2).x;
        float scalar3 = sampleMapWith(actor::scalarNoise3Map, layerSampler, uv3).x;
        float step1 = mat(IGCScalarFrame) < scalar1 ? 1.0 : 0.0;
        step2 = mat(IGCScalarFrame2) < scalar2 ? 1.0 : 0.0;
        step3 = mat(IGCScalarFrame3) < scalar3 ? 1.0 : 0.0;
        float remap1 = saturate((scalar1 - mat(IGCScalarRemapMin)) / (mat(IGCScalarRemapMax) - mat(IGCScalarRemapMin)));
        float remap2 = saturate((scalar2 - mat(IGCScalarRemapMin2)) /
                                (mat(IGCScalarRemapMax2) - mat(IGCScalarRemapMin2)));
        float remap3 = saturate((scalar3 - mat(IGCScalarRemapMin3)) /
                                (mat(IGCScalarRemapMax3) - mat(IGCScalarRemapMin3)));
        cover1 = matOn(IGCScalarUseMap) ? remap1 * step1 : step1;
        bloodMix = max(max(remap1, remap2 * step2), remap3 * step3);
        cover = max(max(cover1, step2), step3);
    }

    /// The layers' normals (read with @p layerSampler), each over the last, then over the unit
    /// tangent normal @p n; unit.
    public float3 over(float3 n, SamplerState layerSampler)
    {
        float3 layer1 = igcUnpack(sampleMapWith(actor::layerNormal1Map, layerSampler, uv1));
        float3 layer2 = igcUnpack(sampleMapWith(actor::layerNormal2Map, layerSampler, uv2));
        float3 layer3 = igcUnpack(sampleMapWith(detailNormalMap3, layerSampler, uv3));
        float weight1 = cover1 * mat(IGCNormalIntensity), weight2 = mat(IGCNormalIntensity2) * step2,
              weight3 = mat(IGCNormalIntensity3) * step3;
        float3 over12 = float3((weight1 * layer2.z) * layer1.x + (layer2.x * weight2) * layer1.z,
                               (weight1 * layer2.z) * layer1.y + (layer2.y * weight2) * layer1.z, layer1.z * layer2.z);
        float invLen12 = rsqrt(dot(over12, over12));
        float overZ12 = invLen12 * over12.z;
        float3 over123 = float3((layer3.z * over12.x) * invLen12 + (layer3.x * weight3) * overZ12,
                                (layer3.z * over12.y) * invLen12 + (layer3.y * weight3) * overZ12, overZ12 * layer3.z);
        float invLen123 = rsqrt(dot(over123, over123));
        float overZ123 = invLen123 * over123.z;
        float3 layered = float3(n.x * overZ123 + (n.z * over123.x) * invLen123,
                                n.y * overZ123 + (n.z * over123.y) * invLen123, overZ123 * n.z);
        return layered * rsqrt(dot(layered, layered));
    }
};

/// Where `IGC_trans_pbr_world_position_opacity_eyelid_movement`'s maps read ActorColorUvs<11, 12>'s
/// transforms: the metal and albedo (TEXCOORD12), the occlusion and normal (13), the first and
/// second detail sets (14), the third and the dye mask (15), the opacity and the scalar layers
/// (17); VfxHeightOpacityUvs's opacity by height on TEXCOORD18.
public struct VfxLitIgcEyelidUvs
{
    [ForceInline] public static float2 metal(Interpolants i) { return i.texcoord12().xy; }
    [ForceInline] public static float2 albedo(Interpolants i) { return i.texcoord12().zw; }
    [ForceInline] public static float2 ao(Interpolants i) { return i.texcoord13().xy; }
    [ForceInline] public static float2 normal(Interpolants i) { return i.texcoord13().zw; }
    [ForceInline] public static float2 detail1(Interpolants i) { return i.texcoord14().xy; }
    [ForceInline] public static float2 detail2(Interpolants i) { return i.texcoord14().zw; }
    [ForceInline] public static float2 detail3(Interpolants i) { return i.texcoord15().xy; }
    [ForceInline] public static float2 dyeMask(Interpolants i) { return i.texcoord15().zw; }
    [ForceInline] public static float2 opacity(Interpolants i) { return i.texcoord17().xy; }
    [ForceInline] public static float2 scalar(Interpolants i) { return i.texcoord17().zw; }
    [ForceInline] public static float heightOpacity(Interpolants i) { return i.texcoord18().x; }
};

/// `IGC_trans_pbr_world_position_opacity_eyelid_movement`: IgcSubsurface's surface without its
/// subsurface: the hero's detail sets by the dye mask under the scalar layers, the blood colour,
/// the hit flash, the vertex colour, wetness, the death darkening and the highlight. Its opacity
/// map by the opacity by height, dithered by the frame's blue noise; opaque where kept. Its
/// specular level, more where the layers cover, is the light's reflectance.
public struct VfxLitFrontIgcEyelid : IVfxLitSpecularFront
{
    public static VfxLitSurface surface(Interpolants i, out float specular)
    {
        actor::Pixel px = actor::Pixel(i);
        // The scalar layers read with the pass's first sampler, which the program shares.
        VfxLitIgcScalarLayers layers = VfxLitIgcScalarLayers(VfxLitIgcEyelidUvs.scalar(i), passSampler1);
        actor::DetailSets sets = actor::DetailSets(VfxLitIgcEyelidUvs.dyeMask(i), VfxLitIgcEyelidUvs.detail1(i),
                                                   VfxLitIgcEyelidUvs.detail2(i), VfxLitIgcEyelidUvs.detail3(i));
        float3 n = layers.over(sets.laid(unpackNormal(sampleMap(normal, VfxLitIgcEyelidUvs.normal(i)).xy)),
                                  passSampler1);
        float3 viewNormal = mul(n, px.tbn);
        actor::HitFlash hit = px.hit(viewNormal);

        float3 tinted = lerp(sampleMap(albedo, VfxLitIgcEyelidUvs.albedo(i)).xyz,
                             mat(IGCBloodColor1).xyz * layers.bloodMix, layers.cover);
        float metalness = sampleMap(metal, VfxLitIgcEyelidUvs.metal(i)).x;
        tinted = hit.over(tinted);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        tinted = actor::vertexColorTinted(tinted, i) * wet.darkening(metalness);

        float roughDetail = sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float opacity = sampleMap(actor::igcOpacityMap, VfxLitIgcEyelidUvs.opacity(i)).x *
                        VfxLitIgcEyelidUvs.heightOpacity(i);
        if (!(opacity >= ditherThreshold(i.position().xy)))
            discard;

        VfxLitSurface s;
        s.albedo = saturate(actor::darkenAndHighlight(tinted, death, highlight));
        s.normal = viewNormal;
        s.roughness = saturate(lerp(roughDetail, mat(FluidRoughness), layers.cover) * wet.smoothing(metalness));
        s.metal = saturate(boostedMetal(metalness));
        s.ao = saturate(sampleMap(ao, VfxLitIgcEyelidUvs.ao(i)).x);
        s.emission = s.albedo * (actor::emitted(highlight, sampleMap(emissiveMaskMap, uvEm).x + hit.emission()) *
                                 mat(EmissiveMultiplier));
        s.alpha = 1.0;
        specular = min(max(mat(IGCSpecularIntensity) * layers.cover, 0.5), mat(IGCSpecularIntensity));
        return s;
    }
};
