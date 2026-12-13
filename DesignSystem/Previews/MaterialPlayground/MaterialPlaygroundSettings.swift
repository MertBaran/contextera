import SwiftUI

enum PlaygroundMaterial: String, CaseIterable, Identifiable {
    case iridescent = "Iridescent"
    case verdant = "Verdant Living"
    case molten = "Molten Glass"
    var id: Self { self }
    var role: String {
        switch self {
        case .iridescent: "Identity"
        case .verdant: "Reassurance"
        case .molten: "Intensity"
        }
    }
    var palette: [UInt32] {
        switch self {
        case .iridescent: CoreColors.identityPalette
        case .verdant: VerdantLivingConfiguration.referencePalette
        case .molten: MoltenGlassConfiguration.referencePalette
        }
    }
}

struct MaterialPlaygroundSettings {
    var iridescent = IridescentConfiguration.oilSlick
    var verdant = VerdantLivingConfiguration.reassurance
    var molten = MoltenGlassConfiguration.intensity
}

extension View {
    @ViewBuilder
    func playgroundMaterial(_ kind: PlaygroundMaterial, settings: MaterialPlaygroundSettings) -> some View {
        switch kind {
        case .iridescent: iridescent(settings.iridescent)
        case .verdant: verdantLiving(settings.verdant)
        case .molten: moltenGlass(settings.molten)
        }
    }
}

struct MaterialParameterSlider: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(value, format: .number.precision(.fractionLength(2)))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range).accessibilityLabel(title)
        }
    }
}

struct OpticalSurfaceControls: View {
    @Binding var surface: OpticalSurfaceConfiguration
    var body: some View {
        Toggle("Animate", isOn: $surface.animated)
        MaterialParameterSlider(title: "Intensity", value: $surface.intensity)
        MaterialParameterSlider(title: "Saturation", value: $surface.saturation)
        MaterialParameterSlider(title: "Domain warp", value: $surface.domainWarpStrength, range: 0...8)
        MaterialParameterSlider(title: "Micro grain", value: $surface.grainIntensity, range: 0...0.2)
        MaterialParameterSlider(title: "Opacity", value: $surface.opacity)
        MaterialParameterSlider(title: "Scale", value: $surface.scale, range: 0.1...8)
        MaterialParameterSlider(title: "Seed", value: $surface.seed, range: 0...100)
        MaterialParameterSlider(title: "Animation speed", value: $surface.animationSpeed, range: 0...2)
        MaterialParameterSlider(title: "Light X", value: $surface.lightDirection.x, range: -1...1)
        MaterialParameterSlider(title: "Light Y", value: $surface.lightDirection.y, range: -1...1)
        MaterialParameterSlider(title: "Light Z", value: $surface.lightDirection.z, range: 0.05...1)
    }
}
