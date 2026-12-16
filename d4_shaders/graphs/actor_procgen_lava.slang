// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_lava_monster_opaque_pbr`: three layers of lava (normal, roughness, colour and
// glow) blended by the vertex colour: one wrapped around the bounds as a cylinder, one
// on the first UV set bent by a distortion map, and a third the vertex colour's red
// lays over both. "Is Ashen" greys it into dull, metallic ash that does not glow.
// No frost, no blood.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The cylinder's maps: read with the folded angle's derivatives, so its seam has none.
float4 lavaCylinderSample(Texture2D<float4> map, float2 uv, float2 grad)
{
    return map.SampleGrad(d4Sampler0, uv, ddxCoarse(grad), ddyCoarse(grad));
}

float3 lavaNormal(float2 xy)
{
    float2 n = xy * 2.0 - 1.0;
    return float3(n, normalZ(n));
}

public struct ProcgenLavaMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), c0 = i.color0();
        float2 uv0 = i.texcoord8().xy;

        // The distortion, on the material's choice of UV.
        float uvType = mat(ChrGlobalUVType);
        float2 uvGlobal = uvType == LayerUv.First ? uv0
                        : uvType == LayerUv.Second ? i.texcoord9().xy
                        : uvType == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(objectPos)
                        : uv0;
        float2 bend = sampleMapWith(tex105, uvNoiseSampler, matTexTransform(4, uvGlobal)).xy * 2.0 - 1.0;
        float strength = mat(UVDistortionGlobalStrength) * mat(UVDistortionGlobalStrength);
        float2 uvBent = float2((gMatTex[0].w + strength * (mat(UVDistortion1UStrength) * bend.x)) +
                                   mad(gMatTex[0].y, uv0.y, gMatTex[0].x * uv0.x),
                               (gMatTex[1].w + strength * (mat(UVDistortion1VStrength) * bend.y)) +
                                   mad(gMatTex[1].y, uv0.y, gMatTex[1].x * uv0.x));
        float2 uvOver = matTexTransform(16, uv0);

        // The cylinder on the projection direction's axes, turned inside out if asked.
        float3 axes = liquidAxes(objectPos.xyz);
        float2 cyl = liquidCylinderUv(mat(InvertCylindricalUVs) > 0.5 ? -axes : axes, liquidAxes(actor::boundsMin().xyz),
                                      liquidAxes(actor::boundsMax().xyz));
        float folded = seamlessTurns(cyl.x);
        float2 grad = float2(folded, cyl.y);
        float2 uvCyl = cyl * 3.0;

        float3 n = lerp(lerp(lavaNormal(sampleMap(tex49, uvBent).xy), lavaNormal(lavaCylinderSample(tex49, uvCyl, grad).xy), c0.w),
                        lavaNormal(sampleMap(tex48, uvOver).xy), c0.x);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3 viewNormal = mul(n, float3x3(tangent.xyz, bitangent, geomNormal));
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        float rough = lerp(lerp(sampleMap(tex114, uvBent).x, lavaCylinderSample(tex114, uvCyl, grad).x, c0.w),
                           sampleMap(tex113, uvOver).x, c0.x);
        float3 base = lerp(lerp(sampleMap(tex15, uvBent).xyz, lavaCylinderSample(tex15, uvCyl, grad).xyz, c0.w),
                           sampleMap(tex13, uvOver).xyz, c0.x);
        float glowMap = lerp(sampleMap(tex203, uvBent).x, lavaCylinderSample(tex203, uvCyl, grad).x, c0.w);
        float lava = lerp(mat(EmissiveMultiplier) * glowMap, sampleMap(tex202, uvOver).x, c0.x);

        // Ash: the colour's hue kept, nearly grey, as bright as the bumps' rough tops.
        bool ashen = mat(IsAshen) > 0.5;
        float3 hsv = rgbToHsv(base);
        float ash = (n.y * 0.349999994) * rough + 0.0500000007;
        float3 color = ashen ? hsvToRgb(float3(hsv.x, min(hsv.y, 0.100000001), ash)) : base;
        float metalness = ashen ? ash : 0.0;

        float3 tinted = color * saturate((actor::hitFlashTint() - 1.0) * hit.tintWeight + 1.0);
        color = hit.proximity * ((tinted - color) + (hit.color - tinted) * saturate(hit.boosted)) + color;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float wetDarken = wet.darkening(metalness);
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (c0.xyz - 1.0) + 1.0);
        color = color * wetDarken;
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();

        actor::Surface s;
        s.albedo = lerp(actor::darkenAndHighlight(color, death, highlight), over.xyz, over.w * glow);
        s.roughness = (ashen ? hsv.z + 0.5 : mat(RoughnessMultiplier) * rough) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * (ashen ? i.texcoord15().y * 3.0 : 1.0);
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (ashen ? 0.0 : lava) + hit.emission()) /
                         readExposure(tex151, exposureSampler) +
                     glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
