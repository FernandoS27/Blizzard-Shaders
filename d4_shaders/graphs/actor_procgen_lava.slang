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

#define mat(name) D4_MAT_##name

/// The cylinder's maps: read with the folded angle's derivatives, so its seam has none.
float4 lavaCylinderSample(Texture2D<float4> map, float2 uv, float2 grad)
{
    return map.SampleGrad(d4Sampler0, uv, d4DdxCoarse(grad), d4DdyCoarse(grad));
}

float3 lavaNormal(float2 xy)
{
    float2 n = xy * 2.0 - 1.0;
    return float3(n, d4NormalZ(n));
}

public struct ProcgenLavaMonster : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), c0 = i.color0();
        float2 uv0 = i.texcoord8().xy;

        // The distortion, on the material's choice of UV.
        float uvType = mat(ChrGlobalUVType);
        float2 uvGlobal = uvType == 0.0 ? uv0
                        : uvType == 2.0 ? i.texcoord9().xy
                        : uvType == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                        : uv0;
        float2 bend = d4SampleWith(tex105, uvNoiseSampler, d4MatTexTransform(4, uvGlobal)).xy * 2.0 - 1.0;
        float strength = mat(UVDistortionGlobalStrength) * mat(UVDistortionGlobalStrength);
        float2 uvBent = float2((gMatTex[0].w + strength * (mat(UVDistortion1UStrength) * bend.x)) +
                                   mad(gMatTex[0].y, uv0.y, gMatTex[0].x * uv0.x),
                               (gMatTex[1].w + strength * (mat(UVDistortion1VStrength) * bend.y)) +
                                   mad(gMatTex[1].y, uv0.y, gMatTex[1].x * uv0.x));
        float2 uvOver = d4MatTexTransform(16, uv0);

        // The cylinder on the projection direction's axes, turned inside out if asked.
        float3 axes = liquidAxes(obj.xyz);
        float2 cyl = liquidCylinderUv(mat(InvertCylindricalUVs) > 0.5 ? -axes : axes, liquidAxes(d4BoundsMin().xyz),
                                      liquidAxes(d4BoundsMax().xyz));
        float folded = d4SeamlessTurns(cyl.x);
        float2 grad = float2(folded, cyl.y);
        float2 uvCyl = cyl * 3.0;

        float3 n = lerp(lerp(lavaNormal(d4Sample(tex49, uvBent).xy), lavaNormal(lavaCylinderSample(tex49, uvCyl, grad).xy), c0.w),
                        lavaNormal(d4Sample(tex48, uvOver).xy), c0.x);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3 nv = mul(n, float3x3(t.xyz, bitangent, g));
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float rough = lerp(lerp(d4Sample(tex114, uvBent).x, lavaCylinderSample(tex114, uvCyl, grad).x, c0.w),
                           d4Sample(tex113, uvOver).x, c0.x);
        float3 base = lerp(lerp(d4Sample(tex15, uvBent).xyz, lavaCylinderSample(tex15, uvCyl, grad).xyz, c0.w),
                           d4Sample(tex13, uvOver).xyz, c0.x);
        float glowMap = lerp(d4Sample(tex203, uvBent).x, lavaCylinderSample(tex203, uvCyl, grad).x, c0.w);
        float lava = lerp(mat(EmissiveMultiplier) * glowMap, d4Sample(tex202, uvOver).x, c0.x);

        // Ash: the colour's hue kept, nearly grey, as bright as the bumps' rough tops.
        bool ashen = mat(IsAshen) > 0.5;
        float3 hsv = d4RgbToHsv(base);
        float ash = (n.y * 0.349999994) * rough + 0.0500000007;
        float3 color = ashen ? d4HsvToRgb(float3(hsv.x, min(hsv.y, 0.100000001), ash)) : base;
        float metalness = ashen ? ash : 0.0;

        float3 tinted = color * saturate((d4HitFlashTint() - 1.0) * hit.tintWeight + 1.0);
        color = hit.proximity * ((tinted - color) + (hit.color - tinted) * saturate(hit.boosted)) + color;
        float wet = d4ActorWetness();
        float wetDarken = d4WetDarken(metalness, wet);
        if (mat(UseVertexColor) > 0.5)
            color = color * (mat(VertexColorInfluence) * (c0.xyz - 1.0) + 1.0);
        color = color * wetDarken;
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();

        D4ActorSurface s;
        s.albedo = lerp(d4DarkenAndHighlight(color, death, highlight), over.xyz, over.w * glow);
        s.roughness = (ashen ? hsv.z + 0.5 : mat(RoughnessMultiplier) * rough) * d4WetRoughness(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = mat(AOMultiplier) * (ashen ? i.texcoord15().y * 3.0 : 1.0);
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (ashen ? 0.0 : lava) + hit.emission()) /
                         d4Exposure(tex151, exposureSampler) +
                     glow;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
