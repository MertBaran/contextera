import SwiftUI

/// Standalone development Canvas. Never injected into a production app scene.
struct MaterialPlayground: View {
    @State private var settings = MaterialPlaygroundSettings()
    @State private var editing = PlaygroundMaterial.iridescent
    @State private var width = 280.0
    @State private var height = 140.0
    @State private var pauseMotion = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                Form {
                    Picker("Material", selection: $editing) {
                        ForEach(PlaygroundMaterial.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("Pause material motion", isOn: $pauseMotion)
                    controls
                    Section("Sample size") {
                        MaterialParameterSlider(title: "Width", value: $width, range: 160...320)
                        MaterialParameterSlider(title: "Height", value: $height, range: 60...260)
                    }
                    Button("Reset all") { settings = MaterialPlaygroundSettings() }
                }
                .formStyle(.grouped)
            }.frame(width: 310)
            Divider()
            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: 20) {
                    gallery(.light)
                    gallery(.dark)
                }.padding(20)
            }
        }
        .frame(width: 1200, height: 900)
        .environment(\.materialMotionPaused, pauseMotion)
    }

    @ViewBuilder private var controls: some View {
        switch editing {
        case .iridescent:
            Section("Thin film") {
                Toggle("Animate", isOn: $settings.iridescent.animated)
                MaterialParameterSlider(title: "Intensity", value: $settings.iridescent.intensity)
                MaterialParameterSlider(title: "Saturation", value: $settings.iridescent.saturation)
                MaterialParameterSlider(title: "Domain warp", value: $settings.iridescent.domainWarpStrength, range: 0...8)
                MaterialParameterSlider(title: "Bands", value: $settings.iridescent.colorBandFrequency, range: 0.1...12)
                MaterialParameterSlider(title: "Metallic", value: $settings.iridescent.metallic)
                MaterialParameterSlider(title: "Grain", value: $settings.iridescent.grainIntensity, range: 0...0.2)
                MaterialParameterSlider(title: "Opacity", value: $settings.iridescent.opacity)
                MaterialParameterSlider(title: "Scale", value: $settings.iridescent.scale, range: 0.1...8)
                MaterialParameterSlider(title: "Seed", value: $settings.iridescent.seed, range: 0...100)
                MaterialParameterSlider(title: "Speed", value: $settings.iridescent.animationSpeed, range: 0...2)
                MaterialParameterSlider(title: "Light X", value: $settings.iridescent.lightDirection.x, range: -1...1)
                MaterialParameterSlider(title: "Light Y", value: $settings.iridescent.lightDirection.y, range: -1...1)
                MaterialParameterSlider(title: "Light Z", value: $settings.iridescent.lightDirection.z, range: 0.05...1)
            }
        case .verdant:
            Section("Pigment & light") {
                MaterialParameterSlider(title: "Pigment density", value: $settings.verdant.pigmentDensity)
                MaterialParameterSlider(title: "Scattering", value: $settings.verdant.scattering)
                MaterialParameterSlider(title: "Cellular detail", value: $settings.verdant.cellularDetail)
                MaterialParameterSlider(title: "Translucency", value: $settings.verdant.translucency)
                OpticalSurfaceControls(surface: $settings.verdant.surface)
            }
        case .molten:
            Section("Thermal glass") {
                MaterialParameterSlider(title: "Temperature", value: $settings.molten.temperature)
                MaterialParameterSlider(title: "Depth", value: $settings.molten.depth)
                MaterialParameterSlider(title: "Viscosity", value: $settings.molten.viscosity)
                MaterialParameterSlider(title: "Emission", value: $settings.molten.emission)
                MaterialParameterSlider(title: "Fresnel", value: $settings.molten.fresnel)
                MaterialParameterSlider(title: "Translucency", value: $settings.molten.translucency)
                OpticalSurfaceControls(surface: $settings.molten.surface)
            }
        }
    }

    private func gallery(_ scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(scheme == .dark ? "Dark appearance" : "Light appearance").font(.title2)
            CoreColorSamples()
            MaterialInteractionSample(settings: settings)
            ForEach(PlaygroundMaterial.allCases) { kind in
                MaterialSampleCard(kind: kind, settings: settings, size: CGSize(width: width, height: height))
            }
        }
        .foregroundStyle(CoreColors.text)
        .padding(20).frame(width: 390)
        .background(CoreColors.canvas, in: RoundedRectangle(cornerRadius: 20))
        .environment(\.colorScheme, scheme)
    }
}

#Preview("contextera · Colors & Materials") {
    MaterialPlayground()
}
