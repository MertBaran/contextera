#pragma once
#include <metal_stdlib>
using namespace metal;

namespace optical {
inline float hash(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
inline float noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + float2(1, 0)), u.x),
               mix(hash(i + float2(0, 1)), hash(i + 1), u.x), u.y);
}
inline float fbm(float2 p) {
    float value = 0, amplitude = 0.5;
    for (int i = 0; i < 4; ++i) {
        value += amplitude * noise(p);
        p = float2(0.8*p.x - 0.6*p.y, 0.6*p.x + 0.8*p.y) * 2.03 + 7.1;
        amplitude *= 0.5;
    }
    return value;
}

inline float2 warped(float2 p, float strength) {
    return p + strength * (float2(fbm(p + 1.7), fbm(p + 8.3)) - 0.5);
}
inline float3 normalFromHeight(float height, float2 position, float strength) {
    float2 dx = dfdx(position), dy = dfdy(position);
    float2 slope = float2(dfdx(height) / max(length(dx), 0.001),
                          dfdy(height) / max(length(dy), 0.001));
    return normalize(float3(-slope * strength, 1.0));
}
inline float3 light(float3 direction) { return normalize(direction + float3(0,0,0.0001)); }
inline float2 coordinates(float2 position, float2 size, float scale, float seed) {
    float extent = max(max(min(size.x,size.y), min(max(size.x,size.y),120.0)*0.35),1.0);
    return (position - size*0.5) / extent * 3.0 * scale
        + float2(seed*0.173,seed*0.317);
}
inline float3 desaturate(float3 rgb, float saturation) {
    return mix(float3(dot(rgb,float3(0.2126,0.7152,0.0722))), rgb, saturation);
}
inline half4 output(float3 rgb, half4 source, float opacity) {
    float alpha = float(source.a)*opacity;
    return half4(half3(clamp(rgb,0.0,1.0)*alpha),half(alpha));
}
}
