#include "Common/OpticalMath.h"
using namespace metal;

// params: pigment density, scattering, cellular detail, translucency.
[[ stitchable ]] half4 verdantLiving(float2 position, half4 source, float2 size, float time,
    float4 controls, float4 surface, float3 lightDirection, float dark, float4 params) {
    using namespace optical;
    float2 p = coordinates(position,size,surface.y,surface.z);
    float breath = sin(time * surface.w * 0.3) * 0.045;
    float2 w = warped(p,controls.z);
    float broad = fbm(w * 0.85 + 4.0);
    float fine = noise(w * 19.0 + 8.1);
    // Abstract pigment cells, never recognizable foliage or veins.
    float cells = smoothstep(0.25,0.8,fine) * params.z;
    float density = 0.3 + params.x*1.9 + broad*0.8 + cells*0.22;
    // Beer-Lambert-style absorption: red/blue attenuate more than the green band.
    float3 absorption = exp(-float3(1.15,0.61,1.65)*density);
    float3 pigment = absorption * float3(0.9,0.93,0.68);
    float3 normal = normalFromHeight(broad + fine*0.015*params.z,p,0.16);
    float3 L = light(lightDirection);
    float diffuse = max(dot(normal,L),0.0);
    float wrap = clamp((dot(normal,L)+0.65)/1.65,0.0,1.0);
    // Diffuse wrapped light and warm subsurface transmission, without specular metal.
    float scatter = (0.3+0.7*wrap) * params.y * (0.42 + 0.25*broad + breath);
    float3 tissue = pigment*(0.72+diffuse*0.28) + float3(0.39,0.45,0.20)*scatter;
    tissue += float3(0.12,0.14,0.06) * params.w * (1.0-absorption.g)*wrap;
    tissue = desaturate(tissue,controls.y);
    tissue *= mix(1.1,0.76,dark);
    float3 neutral = mix(float3(0.58,0.60,0.54),float3(0.23,0.27,0.22),dark);
    float3 rgb = mix(neutral,tissue,controls.x);
    rgb += (hash(position+surface.z)-0.5)*controls.w;
    return output(rgb,source,surface.x);
}
