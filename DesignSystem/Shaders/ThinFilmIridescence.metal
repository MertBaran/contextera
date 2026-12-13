#include "Common/OpticalMath.h"
using namespace metal;

namespace oilfilm {
using namespace optical;
float thickness(float2 p, float warp, float motion) {
    float2 q = float2(fbm(p + 1.7), fbm(p + 8.3));
    float2 r = float2(fbm(p + warp*q + 3.1), fbm(p + warp*q + 12.7));
    float2 w = p + warp * (r - 0.5);
    return 0.38*w.y + 0.19*w.x + 1.35*fbm(w * 0.85) + motion;
}
}

// controls: intensity, saturation, warp, bands
// surface: metallic, grain, opacity, scale; state: seed, speed, dark, reserved
[[ stitchable ]] half4 thinFilmIridescence(float2 position, half4 source, float2 size,
    float time, float4 controls, float4 surface, float4 state, float3 lightDirection) {
    using namespace oilfilm;
    float extent = max(max(min(size.x,size.y), min(max(size.x,size.y),120.0)*0.35),1.0);
    float2 p = (position - size * 0.5) / extent * 3.0 * surface.w;
    p += float2(state.x * 0.173, state.x * 0.317);
    // Slow thickness drift, never hue rotation or a scrolling rainbow.
    float motion = sin(time * state.y * 0.22) * 0.035;
    float field = thickness(p, controls.z, motion);
    float e = 0.012;
    float2 slope = float2(thickness(p + float2(e, 0), controls.z, motion) - field,
                          thickness(p + float2(0, e), controls.z, motion) - field) / e;
    float3 normal = normalize(float3(-slope * 0.12, 1.0));
    float3 light = normalize(lightDirection);
    float cosTheta = sqrt(max(0.1, 1.0 - (1.0 - pow(normal.z, 2.0)) / (1.46*1.46)));
    float nm = 240.0 + (field + 1.5) * controls.w * 145.0;
    // Optical path difference at three representative visible wavelengths, with phase inversion.
    // Averaging adjacent wavelengths softens narrow spectral peaks into a muted metallic film.
    float3 wavelength = float3(650.0, 510.0, 475.0);
    float3 phase = 12.5663706 * 1.46 * nm * cosTheta / wavelength;
    float footprint = max(length(float2(dfdx(nm), dfdy(nm))), 0.01);
    float3 attenuation = exp(-pow(18.35 * footprint / wavelength, float3(2.0)));
    float3 interference = 0.5 - 0.5 * cos(phase) * attenuation;
    interference = mix(interference, 0.5 - 0.5*cos(phase*0.96), 0.22);
    float luminance = dot(interference, float3(0.2126, 0.7152, 0.0722));
    float3 film = mix(float3(luminance), interference, controls.y * 0.75);
    film = mix(float3(0.38, 0.40, 0.47), film * 0.65 + 0.26, 0.8);
    float coverage = smoothstep(0.18, 0.73, fbm(p*0.63 + 24.0));
    float3 base = mix(float3(0.56, 0.57, 0.60), float3(0.23, 0.25, 0.30), state.z);
    float diffuse = 0.78 + 0.22 * max(dot(normal, light), 0.0);
    float specular = pow(max(dot(normal, normalize(light + float3(0,0,1))), 0.0), 36.0);
    float3 rgb = mix(base, film * mix(1.0, 0.78, state.z), controls.x * (0.35 + 0.65*coverage));
    rgb *= mix(1.0, diffuse, surface.x);
    rgb += specular * surface.x * 0.19 * float3(0.92, 0.94, 1.0);
    rgb += (hash(position + state.x) - 0.5) * surface.y;
    float alpha = float(source.a) * surface.z;
    return half4(half3(clamp(rgb, 0.0, 1.0) * alpha), half(alpha));
}
