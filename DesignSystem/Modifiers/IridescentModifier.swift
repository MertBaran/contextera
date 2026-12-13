import SwiftUI

struct IridescentModifier: ViewModifier {
    var configuration: IridescentConfiguration
    func body(content: Content) -> some View {
        content.modifier(OpticalMaterialModifier(configuration: configuration))
    }
}

extension IridescentConfiguration: OpticalMaterialConfiguration {
    func shader(size: CGSize, time: Double, dark: Bool) -> Shader {
        let c = self
        return ShaderLibrary.thinFilmIridescence(
                .float2(Float(size.width), Float(size.height)),
                .float(MaterialShaderSupport.bounded(time, 0...1e8)),
                .float4(MaterialShaderSupport.bounded(c.intensity, 0...1),
                        MaterialShaderSupport.bounded(c.saturation, 0...1),
                        MaterialShaderSupport.bounded(c.domainWarpStrength, 0...8),
                        MaterialShaderSupport.bounded(c.colorBandFrequency, 0.1...12, fallback: 4.1)),
                .float4(MaterialShaderSupport.bounded(c.metallic, 0...1),
                        MaterialShaderSupport.bounded(c.grainIntensity, 0...0.2),
                        MaterialShaderSupport.bounded(c.opacity, 0...1),
                        MaterialShaderSupport.bounded(c.scale, 0.1...8, fallback: 1)),
                .float4(MaterialShaderSupport.bounded(c.seed, -10000...10000),
                        MaterialShaderSupport.bounded(c.animationSpeed, 0...2), dark ? 1 : 0, 0),
                .float3(MaterialShaderSupport.bounded(c.lightDirection.x, -1...1),
                        MaterialShaderSupport.bounded(c.lightDirection.y, -1...1),
                        MaterialShaderSupport.bounded(c.lightDirection.z, 0.05...1, fallback: 1))
            )
    }
}

extension View {
    /// Recolors the view's alpha mask; apply to a shape, not a container holding readable text.
    func iridescent(_ configuration: IridescentConfiguration = .oilSlick) -> some View {
        modifier(IridescentModifier(configuration: configuration))
    }

    func iridescent(intensity: Double, metallic: Double = 0.55, animated: Bool = false) -> some View {
        var configuration = IridescentConfiguration.oilSlick
        configuration.intensity = intensity
        configuration.metallic = metallic
        configuration.animated = animated
        return iridescent(configuration)
    }
}
