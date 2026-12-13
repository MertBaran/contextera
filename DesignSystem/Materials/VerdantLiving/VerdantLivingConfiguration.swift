import SwiftUI

struct VerdantLivingConfiguration: Equatable, OpticalMaterialConfiguration {
    var surface = OpticalSurfaceConfiguration()
    var pigmentDensity: Double = 0.6
    var scattering: Double = 0.55
    var cellularDetail: Double = 0.35
    var translucency: Double = 0.3
    static let reassurance = Self()
    static let referencePalette: [UInt32] = [
        0x253B24, 0x405638, 0x586F43, 0x748B50, 0x91A96B, 0xB1C28A, 0xCED9AE, 0xE3E9CF
    ]
    var animated: Bool { surface.animated }
    var animationSpeed: Double { surface.animationSpeed }

    func shader(size: CGSize, time: Double, dark: Bool) -> Shader {
        let b = MaterialShaderSupport.bounded
        return Shader(function: ShaderLibrary.verdantLiving,
                      arguments: MaterialShaderSupport.arguments(surface, size: size, time: time, dark: dark) + [
                        .float4(b(pigmentDensity, 0...1, 0), b(scattering, 0...1, 0),
                                b(cellularDetail, 0...1, 0), b(translucency, 0...1, 0))
                      ])
    }
}
