import AppKit
import SwiftUI

/// Changes only the native selection paint. SwiftUI retains selection, focus, expansion,
/// keyboard navigation, context menus and accessibility; no delegate replacement or swizzling.
private struct NativeSelectionBridge: NSViewRepresentable {
    // Explicit dependency makes SwiftUI update the bridge after model-driven selections too.
    var selection: AnyHashable
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.resolve = { [weak coordinator = context.coordinator] probe in coordinator?.resolve(from: probe) }
        return view
    }
    func updateNSView(_ view: Probe, context: Context) {
        context.coordinator.resolve(from: view)
        DispatchQueue.main.async { [weak view, weak coordinator = context.coordinator] in
            if let view { coordinator?.resolve(from: view) }
        }
    }
    static func dismantleNSView(_ view: Probe, coordinator: Coordinator) {
        view.resolve = nil
        coordinator.detach()
    }

    final class Probe: NSView {
        var resolve: ((Probe) -> Void)?
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); resolve?(self) }
        override func layout() { super.layout(); resolve?(self) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    @MainActor final class Coordinator {
        private weak var table: NSTableView?
        private var originalHighlight: NSTableView.SelectionHighlightStyle?
        private var observers: [NSObjectProtocol] = []
        private var backgrounds: [SelectionBackground] = []
        private var isRepainting = false
        private var repaintPending = false

        func resolve(from probe: Probe) {
            guard let window = probe.window, let root = window.contentView else { return }
            let anchor = probe.convert(probe.bounds, to: root)
            guard anchor.width > 1, anchor.height > 1 else { return }
            var ancestor = probe.superview
            while let container = ancestor {
                let candidates = tables(in: container).filter { candidate in
                    guard candidate.window === window, candidate.alphaValue > 0, !candidate.isHiddenOrHasHiddenAncestor else { return false }
                    let owner = (candidate.enclosingScrollView as NSView?) ?? candidate
                    let rect = owner.convert(owner.bounds, to: root)
                    let intersection = anchor.intersection(rect)
                    return !intersection.isNull && intersection.width*intersection.height > anchor.width*anchor.height*0.5
                }
                if let candidate = candidates.min(by: { a, b in
                    abs(a.visibleRect.width-anchor.width) < abs(b.visibleRect.width-anchor.width)
                }) {
                    if candidate === table {
                        if candidate.selectionHighlightStyle != .none { candidate.selectionHighlightStyle = .none }
                        scheduleRepaint()
                    } else {
                        attach(candidate)
                    }
                    return
                }
                ancestor = container.superview
            }
        }

        private func tables(in view: NSView) -> [NSTableView] {
            if let table = view as? NSTableView { return [table] }
            return view.subviews.reversed().flatMap { tables(in: $0) }
        }

        private func attach(_ table: NSTableView) {
            detach()
            self.table = table
            originalHighlight = table.selectionHighlightStyle
            table.selectionHighlightStyle = .none
            observe(NSTableView.selectionDidChangeNotification, object: table)
            observe(NSTableView.selectionIsChangingNotification, object: table)
            if let clip = table.enclosingScrollView?.contentView {
                observe(NSView.boundsDidChangeNotification, object: clip)
            }
            if let window = table.window {
                observe(NSWindow.didBecomeKeyNotification, object: window)
                observe(NSWindow.didResignKeyNotification, object: window)
            }
            observe(NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil,
                    center: NSWorkspace.shared.notificationCenter)
            scheduleRepaint()
        }

        private func observe(_ name: Notification.Name, object: AnyObject?, center: NotificationCenter = .default) {
            let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleRepaint() }
            }
            observers.append(token)
        }

        /// Wait for SwiftUI's row reconciliation after native selection notifications.
        private func scheduleRepaint() {
            guard !repaintPending else { return }
            repaintPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.repaintPending = false
                self.repaint()
            }
        }

        private func repaint() {
            guard let table, !isRepainting else { return }
            isRepainting = true
            defer { isRepainting = false }
            let rows = table.selectedRowIndexes.compactMap { table.rowView(atRow: $0, makeIfNecessary: false) }
            let selected = Set(rows.map(ObjectIdentifier.init))
            backgrounds.removeAll { background in
                guard let parent = background.superview, selected.contains(ObjectIdentifier(parent)) else {
                    background.removeFromSuperview()
                    return true
                }
                return false
            }
            for row in rows where !backgrounds.contains(where: { $0.superview === row }) {
                let background = SelectionBackground(frame: row.bounds)
                background.autoresizingMask = [.width, .height]
                row.addSubview(background, positioned: .below, relativeTo: nil)
                backgrounds.append(background)
            }
        }

        func detach() {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
                NSWorkspace.shared.notificationCenter.removeObserver(observer)
            }
            observers.removeAll()
            backgrounds.forEach { $0.removeFromSuperview() }
            backgrounds.removeAll()
            if let table, let originalHighlight { table.selectionHighlightStyle = originalHighlight }
            table = nil
            originalHighlight = nil
        }
    }

    final class SelectionBackground: NSView {
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
        override func draw(_ dirtyRect: NSRect) {
            guard let row = superview as? NSTableRowView, row.isSelected else { return }
            let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 1), xRadius: 6, yRadius: 6)
            NSColor(CoreColors.nativeSelectionSurface).setFill()
            outline.fill()
            let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            if window?.isKeyWindow == true || contrast {
                NSColor(CoreColors.nativeSelectionBorder).withAlphaComponent(contrast ? 1 : 0.7).setStroke()
                outline.lineWidth = contrast ? 2 : 0.75
                outline.stroke()
            }
        }
    }
}

extension View {
    /// Scoped to this List/Table; system colors and other applications are untouched.
    func nativeSelectionAppearance<Selection: Hashable>(selection: Selection) -> some View {
        background(NativeSelectionBridge(selection: AnyHashable(selection)).accessibilityHidden(true).allowsHitTesting(false))
    }
}
