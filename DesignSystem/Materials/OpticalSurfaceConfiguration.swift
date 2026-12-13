import SwiftUI

/// Common geometric and presentation controls; no shared color-mapping algorithm.
struct OpticalSurfaceConfiguration: Equatable, Sendable {
    var intensity: Double = 0.7
    var saturation: Double = 0.7
    var domainWarpStrength: Double = 1.2
    var grainIntensity: Double = 0.025
    var opacity: Double = 1
    var scale: Double = 1
    var seed: Double = 12
    var animated = false
    var animationSpeed: Double = 0.15
    var lightDirection = SIMD3<Double>(-0.4, -0.5, 1)
}

/// Internal rendering contract keeps time and accessibility policy in one place.
protocol OpticalMaterialConfiguration: Sendable {
    var animated: Bool { get }
    var animationSpeed: Double { get }
    func shader(size: CGSize, time: Double, dark: Bool) -> Shader
}

enum MaterialShaderSupport {
    static func bounded(_ value: Double, _ range: ClosedRange<Double>, fallback: Double = 0) -> Float {
        Float(min(max(value.isFinite ? value : fallback, range.lowerBound), range.upperBound))
    }

    static func arguments(_ surface: OpticalSurfaceConfiguration, size: CGSize,
                          time: Double, dark: Bool) -> [Shader.Argument] {
        [
            .float2(Float(size.width), Float(size.height)),
            .float(bounded(time, 0...1e8)),
            .float4(bounded(surface.intensity, 0...1), bounded(surface.saturation, 0...1),
                    bounded(surface.domainWarpStrength, 0...8), bounded(surface.grainIntensity, 0...0.2)),
            .float4(bounded(surface.opacity, 0...1), bounded(surface.scale, 0.1...8, fallback: 1),
                    bounded(surface.seed, -10000...10000), bounded(surface.animationSpeed, 0...2)),
            .float3(bounded(surface.lightDirection.x, -1...1), bounded(surface.lightDirection.y, -1...1),
                    bounded(surface.lightDirection.z, 0.05...1, fallback: 1)),
            .float(dark ? 1 : 0)
        ]
    }
}
