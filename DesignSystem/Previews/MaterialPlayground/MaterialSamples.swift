import SwiftUI

struct MaterialSampleCard: View {
    var kind: PlaygroundMaterial
    var settings: MaterialPlaygroundSettings
    var size: CGSize
    @State private var pressed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(kind.rawValue).font(.headline)
                Spacer()
                Text(kind.role).font(.caption).foregroundStyle(CoreColors.textSecondary)
            }
            HStack(spacing: 4) {
                ForEach(kind.palette, id: \.self) { hex in
                    Color(hex: String(format: "%06X", hex)).frame(height: 22)
                        .help(String(format: "#%06X", hex))
                }
            }.clipShape(RoundedRectangle(cornerRadius: 4))
            RoundedRectangle(cornerRadius: 16).fill(.white)
                .frame(width: size.width, height: size.height)
                .playgroundMaterial(kind, settings: settings)
                .accessibilityLabel("\(kind.rawValue) fill")
            HStack(spacing: 18) {
                Circle().fill(.white).frame(width: 52, height: 52)
                    .playgroundMaterial(kind, settings: settings)
                Capsule().fill(.white).frame(width: 90, height: 24)
                    .playgroundMaterial(kind, settings: settings)
                Image(systemName: "sparkle").font(.system(size: 28))
                    .foregroundStyle(.white).playgroundMaterial(kind, settings: settings)
            }
            HStack {
                Text("Indicators").font(.caption)
                ForEach([6.0, 10.0, 16.0, 24.0], id: \.self) { diameter in
                    Circle().fill(.white).frame(width: diameter, height: diameter)
                        .playgroundMaterial(kind, settings: settings)
                        .help("\(Int(diameter)) pt")
                }
            }
            RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: 2)
                .frame(height: 36).playgroundMaterial(kind, settings: settings)
                .overlay { Text("2 pt stroke").font(.caption) }
            Button { pressed.toggle() } label: {
                Text(pressed ? "Sample active" : "Test interaction")
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(CoreColors.surface, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(.white, lineWidth: pressed ? 3 : 1)
                            .playgroundMaterial(kind, settings: settings)
                    }
            }.buttonStyle(.plain)
            Text("Quiet surface · material overlay")
                .font(.callout).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(CoreColors.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(.white).frame(height: 4)
                        .playgroundMaterial(kind, settings: settings)
                        .padding(.horizontal, 12).allowsHitTesting(false)
                }
            if kind == .iridescent {
                Label("Selected · identity only", systemImage: "checkmark.circle")
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(CoreColors.selectedText)
                    .background(CoreColors.selectedSurface, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(CoreColors.raised.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct CoreColorSamples: View {
    private let colors: [(String, Color)] = [
        ("Primary", CoreColors.primary), ("Secondary", CoreColors.secondary),
        ("Tertiary", CoreColors.tertiary), ("Accent", CoreColors.accent),
        ("Canvas", CoreColors.canvas), ("Surface", CoreColors.surface),
        ("Raised", CoreColors.raised), ("Text", CoreColors.text),
        ("Text secondary", CoreColors.textSecondary), ("Border", CoreColors.border),
        ("Selected", CoreColors.selectedSurface), ("Selected text", CoreColors.selectedText),
        ("Focus", CoreColors.focusRing), ("Disabled", CoreColors.disabledText)
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Core Color System").font(.headline)
            Text("Iridescent-derived · shader independent")
                .font(.caption).foregroundStyle(CoreColors.textSecondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74))], alignment: .leading) {
                ForEach(colors, id: \.0) { label, color in
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 5).fill(color).frame(height: 26)
                            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(CoreColors.border, lineWidth: 0.5) }
                        Text(label).font(.caption2)
                    }
                }
            }
            Text("Readable neutral surface")
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(CoreColors.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(CoreColors.focusRing, lineWidth: 2) }
        }
    }
}
