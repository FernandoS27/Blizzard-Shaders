// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `duriel_body_intro`: env::actorPbr's surface on the sets after TEXCOORD7 (the
// object position), burnt where a dissolve opens: a pattern wrapped around the
// bounds' z axis and scrolling down it, rotated, gates a noise. The burn turns
// the colour a dark red, takes the metal and the emission away, roughens to
// 0.1 and bends the normal toward the pattern's own.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

public struct EnvDurielBodyIntro : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float3 geomNormal = i.viewNormal();
        float3 rim = geomNormal - mat(HitFlashNormalMapInfluence) * geomNormal;
        float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                                 mat(HitFlashFresnelSlope));
        env::PropHitFlash hit = env::propHitFlashAt(fresnel);
        float4 base = sampleMap(albedo, uv23.zw);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 color = clamp(mat(ColorIntensity), 1.0, 100.0) * lerp(hit.tint * base.rgb, flashColor, saturate(hit.strength));
        float emission = sampleMap(tex86, uv67.xy).x * mat(EmissiveMultiplier) + hit.strength;

        float3 f = (i.texcoord7().xyz - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
        float u = angleTurns(f.y * 2.0 - 1.0, f.x * 2.0 - 1.0), v = 1.0 - f.z;
        float rotation = mat(UseRandomRotation) > 0.5 ? 0.0 : mat(Rotation);
        float x = u * 20.0 - 1.0, y = (v * 0.600000024 - scene::time() * 0.100000001) * 2.0 - 1.0;
        float sn = sin(rotation), cs = cos(rotation);
        float2 at = float2(cs * x - sn * y, x * sn + cs * y) * 0.5 + 0.5;

        float edge = max(saturate(powExp2(sampleMap(tex97, at).x, 4.0) * 8.0), 0.0199999996);
        float gate = saturate(sampleMap(tex108, float2(u, v * 1.79999995 + -0.899999976)).x + edge);
        float noise = saturate(pow(sampleMapWith(tex94, dissolveNoiseSampler, at).x, mat(AlphaDissolvePowerMax)));
        float burn = saturate(gate * powExp2((mat(AlphaDissolve) * 2.0 - 1.0) + noise, 4.0));

        // The pattern's normal: its raw texel over the map's, z its own.
        float4 nTexel = sampleMap(normal, uv45.zw), pTexel = sampleMap(tex52, at);
        float3 n = unpackNormal(nTexel.xy);
        float3 pattern = normalize(float3((nTexel.xy + -2.5) + pTexel.xy * 4.0, unpackNormal(pTexel.xy).z));
        float3 bent = normalize(lerp(pattern, n, mat(EnvNormalBlendOverwriteStrength)));

        float rough = sampleMap(roughness, uv67.zw).x, metalness = sampleMap(metal, uv23.xy).x;

        Surface s;
        s.albedo = float3(lerp(color.x, 0.0151749998, burn), color.y - color.y * burn, color.z - color.z * burn);
        s.roughness = lerp(rough, 0.100000001, burn);
        s.metal = metalness - metalness * burn;
        s.ao = sampleMap(ao, uv45.xy).x;
        s.normal = lerp(n, bent, burn);
        s.emission = env::unexposed(emission - burn * emission);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
