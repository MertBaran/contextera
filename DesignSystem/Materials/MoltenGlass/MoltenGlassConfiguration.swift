import SwiftUI

struct MoltenGlassConfiguration: Equatable, OpticalMaterialConfiguration {
    var surface: OpticalSurfaceConfiguration = {
        var value = OpticalSurfaceConfiguration()
        value.intensity = 0.88
        value.saturation = 0.85
        return value
    }()
    /// Normalized artistic temperature, not degrees Kelvin.
    var temperature: Double = 0.65
    var depth: Double = 0.6
    var viscosity: Double = 0.75
    var emission: Double = 0.65
    var fresnel: Double = 0.35
    var translucency: Double = 0.25
    static let intensity = Self()
    static let referencePalette: [UInt32] = [
        0x651507, 0xB92D06, 0xF45108, 0xFF8700, 0xFFBD00, 0xFFE52E, 0xFFF77A, 0xFFFBC8
    ]
    var animated: Bool { surface.animated }
    var animationSpeed: Double { surface.animationSpeed }

    func shader(size: CGSize, time: Double, dark: Bool) -> Shader {
        let b = MaterialShaderSupport.bounded
        return Shader(function: ShaderLibrary.moltenGlass,
                      arguments: MaterialShaderSupport.arguments(surface, size: size, time: time, dark: dark) + [
                        .float4(b(temperature, 0...1, 0), b(depth, 0...1, 0),
                                b(viscosity, 0...1, 0), b(emission, 0...1, 0)),
                        .float2(b(fresnel, 0...1, 0), b(translucency, 0...1, 0))
                      ])
    }
}
