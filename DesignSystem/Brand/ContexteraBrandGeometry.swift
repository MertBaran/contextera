import CoreGraphics

/// Production vector master traced from the approved round-07 study.
/// Coordinates retain the original drawing's proportions; all placements share this master.
enum ContexteraBrandGeometry {
    static let bounds = CGRect(x: 480, y: 125, width: 550, height: 600)
    static let ink: UInt32 = 0x20201E
    static let reversedInk: UInt32 = 0xEDEDF2
    static let inlayBase: UInt32 = 0x839EAE

    static func transform(in rect: CGRect) -> CGAffineTransform {
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                 tx: rect.midX - bounds.midX * scale,
                                 ty: rect.midY - bounds.midY * scale)
    }

    static func fitted(_ path: CGPath, in rect: CGRect) -> CGPath {
        var transform = transform(in: rect)
        return path.copy(using: &transform)!
    }

    /// The C, returning curl and round bezel form one connected silhouette.
    /// The circular aperture is a true transparent hole, not a painted white disc.
    static var silhouette: CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 1019, y: 297))
        p.addCurve(to: CGPoint(x: 774, y: 132), control1: CGPoint(x: 982, y: 201), control2: CGPoint(x: 893, y: 131))
        p.addCurve(to: CGPoint(x: 487, y: 424), control1: CGPoint(x: 610, y: 128), control2: CGPoint(x: 487, y: 254))
        p.addCurve(to: CGPoint(x: 764, y: 716), control1: CGPoint(x: 486, y: 585), control2: CGPoint(x: 607, y: 716))
        p.addCurve(to: CGPoint(x: 993, y: 552), control1: CGPoint(x: 867, y: 717), control2: CGPoint(x: 957, y: 648))
        p.addCurve(to: CGPoint(x: 978, y: 533), control1: CGPoint(x: 999, y: 537), control2: CGPoint(x: 991, y: 531))
        p.addCurve(to: CGPoint(x: 885, y: 547), control1: CGPoint(x: 951, y: 532), control2: CGPoint(x: 921, y: 545))
        p.addCurve(to: CGPoint(x: 778, y: 490), control1: CGPoint(x: 839, y: 545), control2: CGPoint(x: 797, y: 521))
        p.addCurve(to: CGPoint(x: 788, y: 458), control1: CGPoint(x: 787, y: 479), control2: CGPoint(x: 790, y: 469))
        p.addCurve(to: CGPoint(x: 740, y: 416), control1: CGPoint(x: 786, y: 433), control2: CGPoint(x: 767, y: 415))
        p.addCurve(to: CGPoint(x: 689, y: 468), control1: CGPoint(x: 708, y: 414), control2: CGPoint(x: 688, y: 436))
        p.addCurve(to: CGPoint(x: 820, y: 592), control1: CGPoint(x: 691, y: 515), control2: CGPoint(x: 742, y: 565))
        p.addCurve(to: CGPoint(x: 631, y: 477), control1: CGPoint(x: 729, y: 606), control2: CGPoint(x: 649, y: 546))
        p.addCurve(to: CGPoint(x: 689, y: 292), control1: CGPoint(x: 609, y: 402), control2: CGPoint(x: 637, y: 335))
        p.addCurve(to: CGPoint(x: 808, y: 271), control1: CGPoint(x: 725, y: 261), control2: CGPoint(x: 770, y: 259))
        p.addCurve(to: CGPoint(x: 909, y: 358), control1: CGPoint(x: 850, y: 286), control2: CGPoint(x: 885, y: 321))
        p.addCurve(to: CGPoint(x: 928, y: 365), control1: CGPoint(x: 914, y: 368), control2: CGPoint(x: 920, y: 370))
        p.addLine(to: CGPoint(x: 1013, y: 315))
        p.addCurve(to: CGPoint(x: 1019, y: 297), control1: CGPoint(x: 1022, y: 310), control2: CGPoint(x: 1023, y: 305))
        p.closeSubpath()
        p.addEllipse(in: CGRect(x: 705, y: 425, width: 70, height: 70))
        return p
    }

    static var inlay: CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 720, y: 439))
        p.addCurve(to: CGPoint(x: 752, y: 451), control1: CGPoint(x: 730, y: 431), control2: CGPoint(x: 739, y: 447))
        p.addCurve(to: CGPoint(x: 768, y: 464), control1: CGPoint(x: 762, y: 454), control2: CGPoint(x: 769, y: 456))
        p.addCurve(to: CGPoint(x: 740, y: 490), control1: CGPoint(x: 767, y: 478), control2: CGPoint(x: 753, y: 489))
        p.addCurve(to: CGPoint(x: 711, y: 468), control1: CGPoint(x: 723, y: 493), control2: CGPoint(x: 713, y: 481))
        p.addCurve(to: CGPoint(x: 720, y: 439), control1: CGPoint(x: 707, y: 455), control2: CGPoint(x: 711, y: 444))
        p.closeSubpath()
        return p
    }

    /// Fixed, gently warped material bands keep the approved mark stable at every size.
    /// They are vector regions, never a generic rainbow gradient or a photographic texture.
    static var inlayBands: [(path: CGPath, color: UInt32)] {
        let lavender = CGMutablePath()
        lavender.move(to: CGPoint(x: 700, y: 430))
        lavender.addLine(to: CGPoint(x: 780, y: 430))
        lavender.addLine(to: CGPoint(x: 780, y: 451))
        lavender.addCurve(to: CGPoint(x: 700, y: 475), control1: CGPoint(x: 748, y: 450), control2: CGPoint(x: 733, y: 466))
        lavender.closeSubpath()

        let sage = CGMutablePath()
        sage.move(to: CGPoint(x: 700, y: 480))
        sage.addCurve(to: CGPoint(x: 780, y: 465), control1: CGPoint(x: 728, y: 480), control2: CGPoint(x: 748, y: 465))
        sage.addLine(to: CGPoint(x: 780, y: 502))
        sage.addLine(to: CGPoint(x: 700, y: 502))
        sage.closeSubpath()

        let straw = CGMutablePath()
        straw.move(to: CGPoint(x: 735, y: 494))
        straw.addCurve(to: CGPoint(x: 775, y: 473), control1: CGPoint(x: 750, y: 488), control2: CGPoint(x: 765, y: 482))
        straw.addLine(to: CGPoint(x: 780, y: 502))
        straw.addLine(to: CGPoint(x: 735, y: 502))
        straw.closeSubpath()
        return [(lavender, 0xA39AC8), (sage, 0xA4B9A5), (straw, 0xD0CDA5)]
    }
}
