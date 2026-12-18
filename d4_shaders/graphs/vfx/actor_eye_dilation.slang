// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC eye whose pupil breathes (V5 round 5, fork Y2): `IGC_opaque_subsurface_pbr_eye_dilation`,
// the IGC eyelid's scalar layers (graphs/vfx/actor_eye.slang) over maps read about a centre that
// widens and narrows with time, lit through the deferred lights' shading models, which its model
// map picks per pixel (nodes/vfx/actor_lighting_models.slang).

#include "prelude.slangh"
__include "graphs/vfx/actor_eye";

/// The eye's model map (texture 145, the subsurface mask's): the shading model over
/// kEyeModelMapScale, read on its own set [inferred].
public property Texture2D<float4> eyeModelMap { get { return subsurfaceMaskMap; } }
static const float kEyeModelMapScale = 8.0;
/// The pupil's two beats: sines of the time at Speed and at this of it, each moved by 2 into
/// 1..3 and scaled by 1 / 2.7.
static const float kDilationSlowRate = 0.457;
static const float kDilationSineScale = 0.37037036;

/// Where the dilating eye's maps read besides actor::Pixel's uv0 (the colour maps'): the model map
/// and the occlusion on TEXCOORD11, the opacity and the scalar layers on TEXCOORD12.
public struct VfxLitIgcEyeDilationUvs
{
    [ForceInline] public static float2 model(Interpolants i) { return i.texcoord11().xy; }
    [ForceInline] public static float2 ao(Interpolants i) { return i.texcoord11().zw; }
    [ForceInline] public static float2 opacity(Interpolants i) { return i.texcoord12().xy; }
    [ForceInline] public static float2 scalar(Interpolants i) { return i.texcoord12().zw; }
};

/// A lit transparent front that gives its light the specular level and the shading model.
public interface IVfxLitModelFront
{
    static VfxLitSurface surface(Interpolants i, out float specular, out gbuffer::ShadingModel model);
}

/// A light that takes the front's specular level and shading model.
public interface IVfxLitModelLight
{
    static float3 shade(VfxLitSurface s, float specular, gbuffer::ShadingModel model, float3 P, float3 N);
}

/// VfxActorTransparentSpecularUnfogged for a front that also picks the shading model.
public struct VfxActorTransparentModelUnfogged<S : IVfxLitModelFront, F : IVfxLitFacing, L : IVfxLitModelLight>
    : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float specular;
        gbuffer::ShadingModel model;
        VfxLitSurface s = S.surface(i, specular, model);
        float3 P = i.viewPosition();
        return float4(L.shade(s, specular, model, P, F.turn(normalize(s.normal), i)), s.alpha);
    }
};

/// `IGC_opaque_subsurface_pbr_eye_dilation`: VfxLitFrontIgcEyelid's surface on the mesh's uv0
/// without its detail sets, every colour map read about the pupil as it breathes; the vertex
/// fade dithers it out, the opacity map is its alpha, and its model map the light's shading model.
public struct VfxLitFrontIgcEyeDilation : IVfxLitModelFront
{
    /// @p uv scaled about the pupil's centre (Center U, V) by Env Base Offset plus Env Offset
    /// Strength by the two beats' smoothsteps, blended in by a smoothstep of its distance from it
    /// between Min and Max.
    static float2 dilated(float2 uv)
    {
        float slow = saturate((sin((mat(Speed) * kDilationSlowRate) * scene::time()) + 2.0) * kDilationSineScale);
        float fast = saturate((sin(scene::time() * mat(Speed)) + 2.0) * kDilationSineScale);
        float swing = ((3.0 - fast * 2.0) * (3.0 - slow * 2.0)) * mat(EnvOffsetStrength); // formula: smoothsteps
        float push = mat(EnvBaseOffset) + swing * ((slow * fast) * (slow * fast));
        float2 centre = float2(mat(CenterU), mat(CenterV));
        float2 d = uv - centre;
        float s = saturate((sqrt(d.x * d.x + d.y * d.y) - mat(Min)) / (mat(Max) - mat(Min)));
        float w = (s * s) * (3.0 - s * 2.0); // formula: smoothstep
        return w * ((centre - uv) + push * d) + uv;
    }

    /// VfxLitIgcScalarLayers.over with the layers' sum made unit before it tilts @p n; unit.
    static float3 layered(VfxLitIgcScalarLayers layers, float3 n, SamplerState layerSampler)
    {
        float3 layer1 = igcUnpack(sampleMapWith(actor::layerNormal1Map, layerSampler, layers.uv1));
        float3 layer2 = igcUnpack(sampleMapWith(actor::layerNormal2Map, layerSampler, layers.uv2));
        float3 layer3 = igcUnpack(sampleMapWith(detailNormalMap3, layerSampler, layers.uv3));
        float weight1 = layers.cover1 * mat(IGCNormalIntensity), weight2 = mat(IGCNormalIntensity2) * layers.step2,
              weight3 = mat(IGCNormalIntensity3) * layers.step3;
        float3 over12 = float3((weight1 * layer2.z) * layer1.x + (layer2.x * weight2) * layer1.z,
                               (weight1 * layer2.z) * layer1.y + (layer2.y * weight2) * layer1.z, layer1.z * layer2.z);
        float invLen12 = rsqrt(dot(over12, over12));
        float overZ12 = invLen12 * over12.z;
        float3 over123 = float3((layer3.z * over12.x) * invLen12 + (layer3.x * weight3) * overZ12,
                                (layer3.z * over12.y) * invLen12 + (layer3.y * weight3) * overZ12, overZ12 * layer3.z);
        float3 unit = rsqrt(dot(over123, over123)) * over123;
        float3 tilted = float3(n.x * unit.z + unit.x * n.z, n.y * unit.z + unit.y * n.z, n.z * unit.z);
        return tilted * rsqrt(dot(tilted, tilted));
    }

    public static VfxLitSurface surface(Interpolants i, out float specular, out gbuffer::ShadingModel model)
    {
        actor::Pixel px = actor::Pixel(i);
        // The scalar layers read with the pass's first sampler, which the program shares.
        VfxLitIgcScalarLayers layers = VfxLitIgcScalarLayers(VfxLitIgcEyeDilationUvs.scalar(i), passSampler1);
        float2 uv = dilated(px.uv0.xy);
        float3 n = layered(layers, unpackNormal(sampleMap(normal, uv).xy), passSampler1);
        float3 viewNormal = mul(n, px.tbn);
        actor::HitFlash hit = px.hit(viewNormal);

        float3 tinted = lerp(sampleMap(albedo, uv).xyz, mat(IGCBloodColor1).xyz * layers.bloodMix, layers.cover);
        float metalness = sampleMap(metal, uv).x;
        tinted = hit.over(tinted);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        tinted = actor::vertexColorTinted(tinted, i) * wet.darkening(metalness);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        model = gbuffer::ShadingModel(uint(int(sampleMap(eyeModelMap, VfxLitIgcEyeDilationUvs.model(i)).x *
                                               kEyeModelMapScale)));
        if (!fadeKept(i))
            discard;

        VfxLitSurface s;
        s.albedo = saturate(actor::darkenAndHighlight(tinted, death, highlight));
        s.normal = viewNormal;
        s.roughness = saturate(lerp(sampleMap(roughness, uv).x, mat(FluidRoughness), layers.cover) *
                               wet.smoothing(metalness));
        s.metal = saturate(boostedMetal(metalness));
        s.ao = saturate(sampleMap(ao, VfxLitIgcEyeDilationUvs.ao(i)).x);
        s.emission = s.albedo * (actor::emitted(highlight, sampleMap(emissiveMaskMap, uv).x + hit.emission()) *
                                 mat(EmissiveMultiplier));
        s.alpha = sampleMap(actor::igcOpacityMap, VfxLitIgcEyeDilationUvs.opacity(i)).x;
        specular = min(max(mat(IGCSpecularIntensity) * layers.cover, 0.5), mat(IGCSpecularIntensity));
        return s;
    }
};

/// VfxLitOccludedSpecular by the front's shading model (modellight::shade).
public struct VfxLitModelsOccluded : IVfxLitModelLight
{
    public static float3 shade(VfxLitSurface s, float specular, gbuffer::ShadingModel model, float3 P, float3 N)
    {
        modellight::ModelPixel px =
            modellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness, saturate(specular), model);
        return modellight::shade(px, s.ao, s.emission, passSampler3);
    }
};
