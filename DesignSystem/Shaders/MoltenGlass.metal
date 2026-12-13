#include "Common/OpticalMath.h"
using namespace metal;

namespace molten {
// Normalized Planck-like visible radiance at three wavelength samples.
// Temperature is intentionally art-directed into a red -> amber -> pale-yellow range.
float3 thermal(float kelvin) {
    float3 wavelength = float3(700.0,546.0,435.0)*1e-9;
    float3 radiance = 1.0 / (pow(wavelength/700e-9,float3(5.0)) *
        (exp(0.014388/(wavelength*kelvin))-1.0));
    return radiance / max(max(radiance.r, max(radiance.g, radiance.b)),1e-12);
}
}

// field: temperature, depth, viscosity, emission; optics: Fresnel, translucency.
[[ stitchable ]] half4 moltenGlass(float2 position, half4 source, float2 size, float time,
    float4 controls, float4 surface, float3 lightDirection, float dark, float4 field, float2 optics) {
    using namespace optical;
    float2 p = coordinates(position,size,surface.y,surface.z);
    float drift = sin(time*surface.w*0.18)*0.06;
    float2 flow = warped(float2(p.x*mix(1.2,0.65,field.z),
                               p.y*mix(0.9,1.35,field.z)),controls.z);
    flow += float2(drift,drift*0.25)*(1.0-field.z*0.8);
    float fluid = fbm(flow + 3.2);
    float folds = 0.5+0.5*sin(flow.x*mix(3.4,1.7,field.z)+flow.y*0.7+fluid*mix(7.0,4.3,field.z));
    float thickness = 0.2+field.y*(0.4+fluid+folds*0.4);
    float temperature = clamp(field.x+(fluid-0.5)*1.4+(folds-0.5)*0.5,0.0,1.0);
    float kelvin = mix(1300.0,4800.0,temperature);
    float3 radiance = molten::thermal(kelvin) * float3(1.0, 1.0, 0.7);
    float energy = smoothstep(0.08,0.95,temperature);
    // Internal path integration approximation, bounded and confined to the alpha mask.
    float3 transmission = exp(-float3(0.18,0.68,1.5)*thickness);
    float3 internal = radiance*(1.0-exp(-thickness*2.6))*(0.65+field.w*1.6)*energy;
    float3 glass = float3(0.32,0.055,0.018)*transmission + internal;
    glass += radiance * pow(energy,3.0)*field.w*0.22; // restrained internal bloom
    glass = mix(glass,glass*transmission + radiance*0.1,optics.y*0.35);
    float3 normal = normalFromHeight(fluid+folds*0.12,p,mix(0.12,0.3,field.y));
    float3 L = light(lightDirection);
    float fresnel = 0.04+0.96*pow(1.0-max(normal.z,0.0),5.0);
    float specular = pow(max(dot(normal,normalize(L+float3(0,0,1))),0.0),70.0);
    glass += float3(1.0,0.92,0.74)*(fresnel*optics.x*0.3+specular*optics.x*0.17);
    glass /= 1.0 + glass*0.35; // compress highlights before gamut clipping
    glass = desaturate(glass,mix(0.45,1.0,controls.y));
    float3 neutral = mix(float3(0.42,0.34,0.31),float3(0.20,0.14,0.12),dark);
    float3 rgb = mix(neutral,glass,controls.x);
    rgb += (hash(position+surface.z)-0.5)*controls.w;
    // No external glow, flame geometry, or scene sampling.
    return output(rgb,source,surface.x);
}
