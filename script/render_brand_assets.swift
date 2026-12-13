import AppKit
import CoreGraphics

/// Generates app-icon sizes and portable vectors from the same source used by SwiftUI.
/// Compile with DesignSystem/Brand/ContexteraBrandGeometry.swift (see shell entrypoint).
@main
struct BrandAssetRenderer {
    static func rgba(_ hex: UInt32) -> CGColor {
        CGColor(red: CGFloat((hex >> 16) & 255)/255,
                green: CGFloat((hex >> 8) & 255)/255,
                blue: CGFloat(hex & 255)/255, alpha: 1)
    }

    static func drawLogo(_ context: CGContext, in rect: CGRect, reversed: Bool = false) {
        context.saveGState()
        context.setFillColor(rgba(reversed ? ContexteraBrandGeometry.reversedInk : ContexteraBrandGeometry.ink))
        context.addPath(ContexteraBrandGeometry.fitted(ContexteraBrandGeometry.silhouette, in: rect))
        context.fillPath(using: .evenOdd)
        context.addPath(ContexteraBrandGeometry.fitted(ContexteraBrandGeometry.inlay, in: rect))
        context.clip()
        context.setFillColor(rgba(ContexteraBrandGeometry.inlayBase))
        context.fill(rect)
        for band in ContexteraBrandGeometry.inlayBands {
            context.setFillColor(rgba(band.color))
            context.addPath(ContexteraBrandGeometry.fitted(band.path, in: rect))
            context.fillPath()
        }
        context.restoreGState()
    }

    static func bitmap(width: Int, height: Int, draw: (CGContext) -> Void) throws -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        draw(context)
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }

    static func svgPath(_ path: CGPath) -> String {
        var pieces: [String] = []
        func xy(_ p: CGPoint) -> String { String(format: "%.3f %.3f", Double(p.x), Double(p.y)) }
        path.applyWithBlock { pointer in
            let e = pointer.pointee
            switch e.type {
            case .moveToPoint: pieces.append("M"+xy(e.points[0]))
            case .addLineToPoint: pieces.append("L"+xy(e.points[0]))
            case .addQuadCurveToPoint: pieces.append("Q"+xy(e.points[0])+" "+xy(e.points[1]))
            case .addCurveToPoint: pieces.append("C"+xy(e.points[0])+" "+xy(e.points[1])+" "+xy(e.points[2]))
            case .closeSubpath: pieces.append("Z")
            @unknown default: break
            }
        }
        return pieces.joined(separator: " ")
    }

    static func vectorSVG(reversed: Bool = false) -> String {
        let ink = reversed ? ContexteraBrandGeometry.reversedInk : ContexteraBrandGeometry.ink
        let bands = ContexteraBrandGeometry.inlayBands.map {
            "<path d=\"\(svgPath($0.path))\" fill=\"\(String(format: "#%06X", $0.color))\"/>"
        }.joined(separator: "\n")
        return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="480 125 550 600" role="img" aria-label="contextera">
          <defs><clipPath id="inlay"><path d="\(svgPath(ContexteraBrandGeometry.inlay))"/></clipPath></defs>
          <path d="\(svgPath(ContexteraBrandGeometry.silhouette))" fill="\(String(format: "#%06X", ink))" fill-rule="evenodd"/>
          <g clip-path="url(#inlay)">
            <path d="\(svgPath(ContexteraBrandGeometry.inlay))" fill="\(String(format: "#%06X", ContexteraBrandGeometry.inlayBase))"/>
            \(bands)
          </g>
        </svg>
        """
    }

    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let iconFolder = root.appendingPathComponent("Contextera/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
        let brandFolder = root.appendingPathComponent("docs/design/brand-assets", isDirectory: true)
        try FileManager.default.createDirectory(at: brandFolder, withIntermediateDirectories: true)
        let contentsURL = iconFolder.appendingPathComponent("Contents.json")
        var catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: contentsURL)) as! [String: Any]
        var images = catalog["images"] as! [[String: Any]]
        for index in images.indices {
            let size = Int((images[index]["size"] as! String).split(separator: "x")[0])!
            let scale = (images[index]["scale"] as! String) == "2x" ? 2 : 1
            let pixels = size*scale
            let suffix = scale == 2 ? "@2x" : ""
            let filename = "icon_\(size)x\(size)\(suffix).png"
            images[index]["filename"] = filename
            // Draw each target directly from vectors, including 16 pt; never upscale a small bitmap.
            let data = try bitmap(width: pixels, height: pixels) { context in
                let factor = CGFloat(pixels)/1024
                context.scaleBy(x: factor, y: factor)
                let tile = CGPath(roundedRect: CGRect(x: 72, y: 72, width: 880, height: 880),
                                  cornerWidth: 192, cornerHeight: 192, transform: nil)
                context.setFillColor(rgba(0xF5F4F1))
                context.addPath(tile); context.fillPath()
                drawLogo(context, in: CGRect(x: 180, y: 165, width: 664, height: 694))
            }
            try data.write(to: iconFolder.appendingPathComponent(filename))
        }
        catalog["images"] = images
        try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys])
            .write(to: contentsURL)
        try vectorSVG().write(to: brandFolder.appendingPathComponent("contextera-mark.svg"), atomically: true, encoding: .utf8)
        try vectorSVG(reversed: true).write(to: brandFolder.appendingPathComponent("contextera-mark-reversed.svg"), atomically: true, encoding: .utf8)
        let proof = try bitmap(width: 1000, height: 420) { context in
            context.setFillColor(rgba(0xF4F4F7)); context.fill(CGRect(x: 0, y: 0, width: 500, height: 420))
            context.setFillColor(rgba(0x17181F)); context.fill(CGRect(x: 500, y: 0, width: 500, height: 420))
            for (offset, reversed) in [(0.0, false), (500.0, true)] {
                drawLogo(context, in: CGRect(x: offset+155, y: 25, width: 190, height: 200), reversed: reversed)
                for (x, size) in [(45.0, 20.0), (115.0, 28.0), (205.0, 44.0), (325.0, 76.0)] {
                    drawLogo(context, in: CGRect(x: offset+x, y: 320-size/2, width: size, height: size), reversed: reversed)
                }
            }
        }
        try proof.write(to: brandFolder.appendingPathComponent("logo-scale-check.png"))
        print("Rendered 10 macOS app-icon slots, two SVG masters and the Light/Dark scale proof.")
    }
}
