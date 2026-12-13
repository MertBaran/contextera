import SwiftUI

/// Development only: open this file's Canvas; no production scene is changed.
struct IridescentPlayground: View {
    @State private var configuration = IridescentConfiguration.oilSlick
    @State private var selected = true
    @State private var sampleWidth = 300.0
    @State private var sampleHeight = 160.0

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            ScrollView {
                Form {
                    Toggle("Animate film", isOn: $configuration.animated)
                    control("Intensity", $configuration.intensity, 0...1)
                    control("Saturation", $configuration.saturation, 0...1)
                    control("Domain warp", $configuration.domainWarpStrength, 0...8)
                    control("Band frequency", $configuration.colorBandFrequency, 0.1...12)
                    control("Metallic", $configuration.metallic, 0...1)
                    control("Micro grain", $configuration.grainIntensity, 0...0.2)
                    control("Opacity", $configuration.opacity, 0...1)
                    control("Scale", $configuration.scale, 0.1...8)
                    control("Seed", $configuration.seed, 0...100)
                    control("Animation speed", $configuration.animationSpeed, 0...2)
                    control("Light X", $configuration.lightDirection.x, -1...1)
                    control("Light Y", $configuration.lightDirection.y, -1...1)
                    control("Light Z", $configuration.lightDirection.z, 0.05...1)
                    control("Sample width", $sampleWidth, 160...360)
                    control("Sample height", $sampleHeight, 80...260)
                    Button("Reset material") { configuration = .oilSlick }
                }
                .formStyle(.grouped)
            }
            .frame(width: 290)
            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: 16) {
                    samples(.light)
                    samples(.dark)
                }
            }
        }
        .padding(20)
        .frame(width: 1140, height: 820)
    }

    private func control(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue, format: .number.precision(.fractionLength(2)))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }

    private func samples(_ scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(scheme == .dark ? "Dark · Oil film" : "Light · Oil film").font(.title2)
            RoundedRectangle(cornerRadius: 18).fill(.white)
                .iridescent(configuration)
                .frame(width: sampleWidth, height: sampleHeight)
                .accessibilityLabel("Oil film surface")
            HStack(spacing: 20) {
                Circle().fill(.white).iridescent(configuration).frame(width: 88, height: 88)
                Capsule().fill(.white).iridescent(configuration).frame(width: 160, height: 38)
            }
            Text("Border / stroke").font(.caption).foregroundStyle(.secondary)
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white, lineWidth: 3).iridescent(configuration)
                .frame(height: 60)
            Button {} label: {
                Text("Create context").fontWeight(.medium).padding(.horizontal, 18).padding(.vertical, 10)
                    .background(Theme.surface, in: Capsule())
                    .overlay { Capsule().strokeBorder(.white, lineWidth: 2).iridescent(configuration) }
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 8) {
                Text("A surface for ideas").font(.headline)
                Text("Readable content lives on a semantic surface. The film remains an independent accent.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .top) {
                IridescentMaterial(configuration: configuration).frame(height: 5)
                    .clipShape(Capsule()).padding(.horizontal, 16)
            }
            Button { selected.toggle() } label: {
                HStack {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    Text("Selected context")
                    Spacer()
                    Circle().fill(.white).iridescent(configuration).frame(width: 12, height: 12)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(.white, lineWidth: 2)
                            .iridescent(configuration)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
        }
        .padding(20).frame(width: 400)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 20))
        .environment(\.colorScheme, scheme)
    }
}

#Preview("Oil film · Material playground") {
    IridescentPlayground()
}
