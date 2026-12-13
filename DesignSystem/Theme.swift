import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Neutral surfaces inherit the oil film's chromatic identity. Materials stay at the edges.
/// Files speak sans; ideas (contexts) speak serif.
enum Theme {
    static let canvas = CoreColors.canvas
    static let sidebar = Color(light: 0xECEDEB, dark: 0x151618)
    static let surface = CoreColors.surface
    static let raised = CoreColors.raised
    static let hairline = CoreColors.border.opacity(0.55)
    static let accent = CoreColors.accent
    static let accentSoft = CoreColors.selectedSurface
    static let text = CoreColors.text
    static let textSecondary = CoreColors.textSecondary
    static let focusRing = CoreColors.focusRing

    static let radius: CGFloat = 12
    static let smallRadius: CGFloat = 7

    /// Serif, for anything that is a thought rather than a file.
    static func idea(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

extension Color {
    init(light: UInt32, lightAlpha: CGFloat = 1, dark: UInt32, darkAlpha: CGFloat = 1) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(rgb: isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }

    /// `#RRGGBB`; falls back to gray for anything else.
    init(hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        self.init(nsColor: NSColor(rgb: UInt32(digits, radix: 16) ?? 0x8E8E93, alpha: 1))
    }

    var hexString: String {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return ContextKind.defaultColor }
        return String(format: "#%02X%02X%02X", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255))
    }
}

private extension NSColor {
    convenience init(rgb: UInt32, alpha: CGFloat) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }
}

// MARK: - File icons and type names

/// Icons and type names are looked up once per extension (or per package path, since apps carry their own
/// icon) instead of once per row, which keeps large tables scrolling smoothly.
enum FileIcons {
    private static let icons = NSCache<NSString, NSImage>()
    private static let names = NSCache<NSString, NSString>()

    static func icon(for node: FileNode) -> NSImage {
        let key: String
        switch node.kind {
        case .folder: key = "/folder"
        case .package: key = node.path
        case .file: key = "." + node.fileExtension
        }
        if let cached = icons.object(forKey: key as NSString) { return cached }

        let image: NSImage
        switch node.kind {
        case .folder:
            image = NSWorkspace.shared.icon(for: .folder)
        case .package:
            image = FileManager.default.fileExists(atPath: node.path)
                ? NSWorkspace.shared.icon(forFile: node.path)
                : NSWorkspace.shared.icon(for: utType(node) ?? .package)
        case .file:
            image = NSWorkspace.shared.icon(for: utType(node) ?? .data)
        }
        icons.setObject(image, forKey: key as NSString)
        return image
    }

    /// "PDF document", "Folder", "Application"…
    static func typeName(for node: FileNode, language: AppLanguage) -> String {
        if node.kind == .folder { return L10n.text(.folder, language) }
        let key = language.rawValue + "." + node.kind.rawValue + "." + node.fileExtension
        if let cached = names.object(forKey: key as NSString) { return cached as String }
        let name = utType(node)?.localizedDescription
            ?? (node.fileExtension.isEmpty ? L10n.text(.document, language) : node.fileExtension.uppercased())
        names.setObject(name as NSString, forKey: key as NSString)
        return name
    }

    private static func utType(_ node: FileNode) -> UTType? {
        node.fileExtension.isEmpty ? nil : UTType(filenameExtension: node.fileExtension)
    }
}

struct ItemIconView: View {
    var symbol: String
    var image: Data? = nil
    var color: String = ContextKind.defaultColor
    var size: CGFloat = 18
    var fallback: String = IconChoices.setSymbol

    var body: some View {
        if let image, let nsImage = NSImage(data: image) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        } else {
            let name = symbol.isEmpty ? fallback : symbol
            Image(systemName: name)
                .font(.system(size: size * 0.55, weight: .semibold))
                .foregroundStyle(Color(hex: color))
                .frame(width: size, height: size)
                .background(Color(hex: color).opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        }
    }
}

struct FileIcon: View {
    let node: FileNode
    var size: CGFloat = 16

    var body: some View {
        Image(nsImage: FileIcons.icon(for: node))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .opacity(node.isMissing ? 0.4 : 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Shared pieces

/// Pill-shaped switcher; the selected segment carries a sliding highlight so the current choice is
/// unmistakable at a glance.
enum CardMetrics {
    static let width: CGFloat = 300
    static let height: CGFloat = 92
    static var columns: [GridItem] {
        [GridItem(.adaptive(minimum: width, maximum: width), spacing: 10)]
    }
}

struct SheetActions: View {
    let cancelTitle: String
    let confirmTitle: String
    var confirmDisabled = false
    /// Return confirms. Turn this off when Return must stay in a search field.
    var confirmsOnReturn = true
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        HStack {
            Button(cancelTitle, action: onCancel)
            Spacer()
            confirm
        }
    }

    @ViewBuilder
    private var confirm: some View {
        let button = Button(confirmTitle, action: onConfirm)
            .disabled(confirmDisabled)
        if confirmsOnReturn {
            button.keyboardShortcut(.defaultAction)
        } else {
            button
        }
    }
}

struct PillSwitcher<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let accessibilityTitle: (Value) -> String
    let label: (Value) -> Label<Text, Image>
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { selection = option }
                } label: {
                    label(option)
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .foregroundStyle(isSelected ? Theme.accent : .secondary)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Theme.surface)
                                    .overlay { IdentityBorder(shape: Capsule(), width: 1) }
                                    .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(accessibilityTitle(option))
                .accessibilityRepresentation {
                    Button(accessibilityTitle(option)) { selection = option }
                        .accessibilityIdentifier("app-view-\(String(describing: option))")
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
        }
        .padding(3)
        .background(Theme.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline))
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// A small colored chip naming a context.
struct ContextChip: View {
    let context: ContextItem
    var language: AppLanguage = .en

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Color(hex: context.color))
                .frame(width: 6, height: 6)
            Text(context.title)
                .font(Theme.idea(11.5))
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color(hex: context.color).opacity(0.13), in: Capsule())
        .opacity(context.status.isClosed ? 0.6 : 1)
        .help("\(language.pick(en: context.kindName, tr: context.kindNameTR)) · \(language.pick(en: context.status.name, tr: context.status.nameTR))")
    }
}

/// Kind symbol in the kind's color, on a soft tile.
struct KindBadge: View {
    let symbol: String
    let color: String
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(Color(hex: color))
            .frame(width: size, height: size)
            .background(Color(hex: color).opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.3))
            .accessibilityHidden(true)
    }
}

extension View {
    /// The standard raised surface used for panels.
    func card(padding: CGFloat = 0) -> some View {
        self
            .padding(padding)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline, lineWidth: 0.75))
    }
}

extension Duration {
    /// "about 2 min", "less than a minute"…
    static func approximate(_ seconds: TimeInterval) -> String {
        if seconds < 5 { return "a few seconds" }
        if seconds < 60 { return "about \(Int((seconds / 5).rounded(.up)) * 5) s" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "about \(minutes) min" }
        return String(format: "about %.1f h", seconds / 3600)
    }
}
