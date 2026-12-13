import SwiftUI

/// Contexts, the assets linked to them, and the relations between contexts.
struct GraphView: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    @EnvironmentObject private var collectionState: CollectionsModel
    /// When set, only these contexts are drawn. Nil draws every context. Ignored when `place` is set.
    var focusContextIDs: Set<String>? = nil
    /// The rows of the place being viewed: a folder, a set, or a context. The graph draws these, not the whole map.
    var place: [BrowseEntry]? = nil
    /// When true, the side panel opens as soon as a node is selected. Workspace turns this off and uses the info button.
    var detailFollowsSelection = true
    var detailOpen = true
    var onInspect: () -> Void = {}
    var onCloseDetail: () -> Void = {}
    /// Reports the selected row id (`set:`, `ctx:`, `file:`) so the surrounding inspector can show it.
    var onSelect: (String?) -> Void = { _ in }
    let onOpenAsset: (FileNode) -> Void

    /// Unit-square positions, so the layout survives window resizes.
    @State private var positions: [String: CGPoint] = [:]
    @State private var selectedID: String?
    @State private var relatingAsset: RowTarget?
    @State private var addingAsset: String?
    @State private var exploration = GraphExploration()
    @State private var assetsByContext: [String: [String]] = [:]
    @State private var displayed = Graph(contexts: [], links: [], relations: [], language: .en)
    @State private var placeShown = 24

    var body: some View {
        canvas(displayed)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .inspector(isPresented: Binding(get: { showPanel }, set: { if !$0 { closeDetail() } })) {
                if let selectedID, let node = displayed.nodes.first(where: { $0.id == selectedID }) {
                    detail(node)
                } else {
                    ContentUnavailableView(
                        model.t(.noSelection),
                        systemImage: "info.circle",
                        description: Text(model.t(.noSelectionDetail))
                    )
                }
            }
        .onAppear { sync() }
        .onChange(of: contextState.revision) { sync() }
        .onChange(of: collectionState.revision) { sync() }
        .onChange(of: model.language) { refreshGraph() }
        .onChange(of: focusContextIDs) { sync() }
        .onChange(of: place?.map(\.id) ?? []) { placeShown = 24; sync() }
        .sheet(isPresented: Binding(get: { addingAsset != nil }, set: { if !$0 { addingAsset = nil } })) {
            if let addingAsset {
                AddToCollectionSheet(model: model, assetIDs: [addingAsset])
            }
        }
        .sheet(item: $relatingAsset) { target in
            RelateFileSheet(model: model, sourceID: target.id)
        }
    }

    private var pool: Set<String> {
        focusContextIDs ?? Set(contextState.contexts.map(\.id))
    }

    private var showPanel: Bool {
        if detailFollowsSelection { return selectedID != nil }
        return detailOpen
    }

    private func closeDetail() {
        selectedID = nil
        onSelect(nil)
        onCloseDetail()
    }

    private func choose(_ node: Graph.Node) {
        selectedID = node.id
        onSelect(browseID(of: node))
    }

    private func browseID(of node: Graph.Node) -> String {
        switch node.content {
        case .context(let item): return "ctx:\(item.id)"
        case .asset(let asset): return "file:\(asset.id)"
        case .collection(let item): return "set:\(item.id)"
        }
    }

    private func makeGraph() -> Graph {
        if let place {
            return Graph(
                entries: Array(place.prefix(placeShown)),
                relations: contextState.allRelations,
                collectionEdges: collectionState.relations,
                links: contextState.allLinks,
                language: model.language
            )
        }
        let open = exploration.opened.intersection(pool)
        let visibleAssets = exploration.visibleAssets(assetsByContext)
        return Graph(
            contexts: contextState.contexts.filter { open.contains($0.id) },
            links: contextState.allLinks.filter { open.contains($0.context.id) && visibleAssets.contains($0.asset.id) },
            relations: contextState.allRelations.filter { open.contains($0.sourceID) && open.contains($0.targetID) },
            language: model.language
        )
    }

    private func sync() {
        if place != nil {
            refreshGraph()
            return
        }
        rebuildAssets()
        absorb()
        refreshGraph()
    }

    /// One opening: every context in scope is on the map. A context's items are drawn when they fit;
    /// a crowded context stays collapsed until it is opened further.
    private func absorb() {
        var next = exploration
        let ids = pool
        for id in ids {
            next.opened.insert(id)
            let total = assetsByContext[id]?.count ?? 0
            if next.revealed[id] == nil {
                next.revealed[id] = total <= GraphExploration.page ? total : 0
            }
        }
        next.opened = next.opened.intersection(ids)
        exploration = next
    }

    private func refreshGraph() {
        let next = makeGraph()
        let changed = displayed.signature != next.signature
        displayed = next
        if changed { relayout(next) }
    }

    @ViewBuilder
    private func canvas(_ graph: Graph) -> some View {
        Group {
            if graph.nodes.isEmpty {
                MaterialEmptyState(title: model.t(.graphEmpty), description: model.t(.graphEmptyDetail))
            } else {
                GeometryReader { proxy in
                    let size = proxy.size
                    ZStack {
                        GraphPaper()
                        Canvas { context, _ in
                            draw(graph.edges, in: &context, size: size)
                        }
                        if let selectedID {
                            Path { path in
                                for edge in graph.edges where edge.sourceID == selectedID || edge.targetID == selectedID {
                                    path.move(to: point(edge.sourceID, in: size))
                                    path.addLine(to: point(edge.targetID, in: size))
                                }
                            }
                            .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .iridescent(.identityEdge)
                            .allowsHitTesting(false).accessibilityHidden(true)
                        }
                        ForEach(graph.nodes) { node in
                            nodeView(node)
                                .position(point(node.id, in: size))
                                .gesture(drag(node.id, in: size))
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { selectedID = nil }
                    .overlay(alignment: .bottom) {
                        if let place, place.count > placeShown {
                            Button(String(format: model.t(.graphMore), min(place.count - placeShown, 24))) {
                                placeShown += 24
                                refreshGraph()
                            }
                            .buttonStyle(.bordered)
                            .padding(8)
                        }
                    }
                }
            }
        }
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: Theme.radius))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    @ViewBuilder
    private func detail(_ node: Graph.Node) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(detailTitle(node))
                    .font(Theme.idea(16, weight: .medium))
                    .lineLimit(1)
                Spacer()
                Button {
                    selectedID = nil
                    onCloseDetail()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .help(model.t(.cancel))
            }
            if case .context(let item) = node.content {
                let hidden = exploration.hiddenCount(item.id, assets: assetsByContext)
                if hidden > 0 {
                    Button(String(format: model.t(.graphMore), min(hidden, GraphExploration.page))) {
                        open(item.id)
                    }
                }
            }
            switch node.content {
            case .context(let item):
                ContextDetailView(model: model, context: item, onOpenContext: { open($0) }, showsWindowTitle: false)
            case .asset(let asset):
                AssetInspector(model: model, asset: asset, onOpenContext: { open($0) })
            case .collection(let item):
                CollectionEditorSheet(model: model, existing: item, parentID: item.parentID, embedded: true)
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func detailTitle(_ node: Graph.Node) -> String {
        switch node.content {
        case .context(let item): return item.title
        case .asset(let asset): return asset.name
        case .collection(let item): return item.name
        }
    }

    /// Selects a context and, when its items are crowded, spreads the next page around it.
    private func open(_ contextID: String) {
        selectedID = "c:\(contextID)"
        onSelect("ctx:\(contextID)")
        let relations = contextState.allRelations.map { ($0.sourceID, $0.targetID) }
        exploration = exploration.opening(contextID, assets: assetsByContext, relations: relations)
        refreshGraph()
    }

    private func rebuildAssets() {
        var map: [String: [String]] = [:]
        var seen: [String: Set<String>] = [:]
        for link in contextState.allLinks {
            if seen[link.context.id, default: []].insert(link.asset.id).inserted {
                map[link.context.id, default: []].append(link.asset.id)
            }
        }
        assetsByContext = map
    }

    // MARK: Nodes

    @ViewBuilder
    private func nodeView(_ node: Graph.Node) -> some View {
        let isSelected = selectedID == node.id
        switch node.content {
        case .context(let item):
            Label(item.title, systemImage: item.symbol)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .font(.callout.weight(.medium))
                .background(isSelected ? Theme.accentSoft : Theme.surface, in: Capsule())
                .overlay {
                    if isSelected { IdentityBorder(shape: Capsule()) }
                    else { Capsule().strokeBorder(Theme.hairline, lineWidth: 0.75) }
                }
                .foregroundStyle(isSelected ? CoreColors.selectedText : Theme.text)
                .shadow(color: .black.opacity(0.055), radius: 6, y: 3)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .opacity(item.status.isClosed ? 0.55 : 1)
                .frame(maxWidth: 200)
                .help(String(format: model.t(.contextHelp), model.language.pick(en: item.kindName, tr: item.kindNameTR), model.language.pick(en: item.status.name, tr: item.status.nameTR)))
                .onTapGesture {
                    if NSApp.currentEvent?.clickCount == 2 {
                        model.sidebarSelection = .context(item.id)
                    } else {
                        open(item.id)
                        onInspect()
                    }
                }
                .overlay(alignment: .topTrailing) {
                    let hidden = exploration.hiddenCount(item.id, assets: assetsByContext)
                    if hidden > 0 {
                        Text("+\(hidden)")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Theme.raised, in: Capsule())
                            .foregroundStyle(Theme.text)
                            .overlay { Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5) }
                            .offset(x: 8, y: -8)
                    }
                }
                .accessibilityAddTraits(.isButton)
                .contextMenu {
                    Button(model.t(.viewDetails)) {
                        choose(node)
                        onInspect()
                    }
                    Button(model.t(.open)) { model.sidebarSelection = .context(item.id) }
                }

        case .collection(let item):
            Label(item.name, systemImage: item.iconSymbol.isEmpty ? IconChoices.setSymbol : item.iconSymbol)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .font(.callout.weight(.medium))
                .background(isSelected ? Theme.accentSoft : Theme.surface, in: Capsule())
                .overlay {
                    if isSelected { IdentityBorder(shape: Capsule()) }
                    else { Capsule().strokeBorder(Theme.hairline, lineWidth: 0.75) }
                }
                .foregroundStyle(isSelected ? CoreColors.selectedText : Theme.text)
                .shadow(color: .black.opacity(0.055), radius: 6, y: 3)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .frame(maxWidth: 200)
                .onTapGesture {
                    if NSApp.currentEvent?.clickCount == 2 {
                        model.sidebarSelection = .collection(item.id)
                    } else {
                        choose(node)
                        onInspect()
                    }
                }
                .contextMenu {
                    Button(model.t(.viewDetails)) {
                        choose(node)
                        onInspect()
                    }
                    Button(model.t(.open)) { model.sidebarSelection = .collection(item.id) }
                }

        case .asset(let asset):
            VStack(spacing: 2) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: asset.path))
                    .resizable()
                    .frame(width: 28, height: 28)
                    .opacity(asset.isMissing ? 0.4 : 1)
                Text(asset.name)
                    .font(.caption)
                    .lineLimit(1)
                    .strikethrough(asset.isMissing)
                    .padding(.horizontal, 4)
                    .foregroundStyle(Theme.text)
                    .background(isSelected ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 4))
                    .overlay { if isSelected { IdentityBorder(shape: RoundedRectangle(cornerRadius: 4), width: 1) } }
            }
            .frame(maxWidth: 140)
            .help(asset.isMissing
                  ? String(format: model.t(.assetMissingHelp), asset.path)
                  : String(format: model.t(.assetHelp), asset.path))
            .onTapGesture {
                if NSApp.currentEvent?.clickCount == 2 {
                    if !asset.isMissing { onOpenAsset(asset) }
                } else {
                    choose(node)
                }
            }
            .contextMenu {
                Button(model.t(.viewDetails)) {
                    choose(node)
                    onInspect()
                }
                Button(model.t(.open)) { if !asset.isMissing { onOpenAsset(asset) } }
                    .disabled(asset.isMissing)
                Button(model.t(.relateFiles)) {
                    let fileID = asset.id
                    DispatchQueue.main.async { relatingAsset = RowTarget(id: fileID) }
                }
                Button(model.t(.addToSet)) { addingAsset = asset.id }
                Button(model.t(.showInFinder)) {
                    NSWorkspace.shared.activateFileViewerSelecting([asset.url])
                }
                .disabled(asset.isMissing)
            }
            .accessibilityAddTraits(.isButton)
        }
    }

    private func drag(_ id: String, in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                guard size.width > 0, size.height > 0 else { return }
                positions[id] = CGPoint(
                    x: min(max(value.location.x / size.width, 0.03), 0.97),
                    y: min(max(value.location.y / size.height, 0.03), 0.97)
                )
            }
    }

    // MARK: Edges

    private func draw(_ edges: [Graph.Edge], in context: inout GraphicsContext, size: CGSize) {
        for edge in edges {
            let from = point(edge.sourceID, in: size)
            let to = point(edge.targetID, in: size)
            var path = Path()
            path.move(to: from)
            path.addLine(to: to)

            let connected = selectedID == edge.sourceID || selectedID == edge.targetID
            let color: Color = edge.isRelation ? Theme.accent : Theme.textSecondary
            context.stroke(path, with: .color(color.opacity(connected ? 0.85 : 0.35)),
                           style: StrokeStyle(lineWidth: edge.isRelation ? 1.5 : 1, dash: edge.isRelation ? [] : [4, 3]))

            if edge.isRelation {
                drawArrowhead(in: &context, from: from, to: to, color: color)
            }

            let mid = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            context.draw(
                Text(edge.label).font(.caption2).foregroundStyle(color),
                at: CGPoint(x: mid.x, y: mid.y - 8)
            )
        }
    }

    private func drawArrowhead(in context: inout GraphicsContext, from: CGPoint, to: CGPoint, color: Color) {
        let dx = to.x - from.x, dy = to.y - from.y
        let length = max(hypot(dx, dy), 1)
        // Stop short of the target node's label.
        let tip = CGPoint(x: to.x - dx / length * 28, y: to.y - dy / length * 28)
        let angle = atan2(dy, dx)
        var head = Path()
        head.move(to: tip)
        head.addLine(to: CGPoint(x: tip.x - 9 * cos(angle - .pi / 7), y: tip.y - 9 * sin(angle - .pi / 7)))
        head.addLine(to: CGPoint(x: tip.x - 9 * cos(angle + .pi / 7), y: tip.y - 9 * sin(angle + .pi / 7)))
        head.closeSubpath()
        context.fill(head, with: .color(color))
    }

    // MARK: Layout

    private func point(_ id: String, in size: CGSize) -> CGPoint {
        let unit = positions[id] ?? CGPoint(x: 0.5, y: 0.5)
        return CGPoint(x: unit.x * size.width, y: unit.y * size.height)
    }

    private func relayout(_ graph: Graph) {
        let placed = Set(positions.keys)
        var seeded = positions
        for node in graph.nodes where seeded[node.id] == nil {
            seeded[node.id] = nearExistingNeighbor(of: node.id, in: graph)
        }
        let pinned = placed.intersection(graph.nodes.map(\.id))
        positions = GraphLayout.layout(
            ids: graph.nodes.map(\.id),
            edges: graph.edges.map { ($0.sourceID, $0.targetID) },
            initial: seeded,
            pinned: pinned
        )
    }

    /// Drops a newly opened node beside a neighbor that is already on the map.
    private func nearExistingNeighbor(of id: String, in graph: Graph) -> CGPoint {
        let neighbors = graph.edges.compactMap { edge -> CGPoint? in
            if edge.sourceID == id { return positions[edge.targetID] }
            if edge.targetID == id { return positions[edge.sourceID] }
            return nil
        }
        let base: CGPoint
        if neighbors.isEmpty {
            base = CGPoint(x: 0.5, y: 0.5)
        } else {
            base = CGPoint(
                x: neighbors.map(\.x).reduce(0, +) / Double(neighbors.count),
                y: neighbors.map(\.y).reduce(0, +) / Double(neighbors.count)
            )
        }
        let turn = id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let angle = Double(turn % 12) / 12 * 2 * .pi
        return CGPoint(
            x: min(max(base.x + cos(angle) * 0.16, 0.06), 0.94),
            y: min(max(base.y + sin(angle) * 0.16, 0.06), 0.94)
        )
    }
}

/// Which contexts are on the explore map, and how many of each context's items have been drawn.
struct GraphExploration: Equatable {
    var opened: Set<String> = []
    var revealed: [String: Int] = [:]
    static let page = 24

    /// Opens `id`, pulls in the contexts it is tied to, and reveals the next page of its items.
    func opening(_ id: String, assets: [String: [String]], relations: [(String, String)]) -> GraphExploration {
        var next = self
        next.opened.insert(id)
        for (source, target) in relations {
            if source == id { next.opened.insert(target) }
            if target == id { next.opened.insert(source) }
        }
        let total = assets[id]?.count ?? 0
        let current = revealed[id] ?? 0
        if current < total {
            let step = current == 0 ? min(Self.page, total) : Self.page
            next.revealed[id] = min(total, current + step)
        }
        return next
    }

    func visibleAssets(_ assets: [String: [String]]) -> Set<String> {
        var ids = Set<String>()
        for (context, limit) in revealed where opened.contains(context) {
            for asset in assets[context, default: []].prefix(limit) {
                ids.insert(asset)
            }
        }
        return ids
    }

    func hiddenCount(_ id: String, assets: [String: [String]]) -> Int {
        max(0, (assets[id]?.count ?? 0) - (revealed[id] ?? 0))
    }
}

/// The drawable graph derived from the model.
private struct Graph {
    enum Content {
        case context(ContextItem)
        case asset(FileNode)
        case collection(CollectionItem)
    }

    struct Node: Identifiable {
        let id: String
        let content: Content
    }

    struct Edge: Identifiable {
        let id: String
        let sourceID: String
        let targetID: String
        let label: String
        let isRelation: Bool
    }

    let nodes: [Node]
    let edges: [Edge]

    init(contexts: [ContextItem], links: [AssetLink], relations: [ContextEdge], language: AppLanguage) {
        var nodes = contexts.map { Node(id: "c:\($0.id)", content: .context($0)) }
        var seenAssets = Set<String>()
        for link in links where seenAssets.insert(link.asset.id).inserted {
            nodes.append(Node(id: "a:\(link.asset.id)", content: .asset(link.asset)))
        }
        self.nodes = nodes

        edges = Self.linkEdges(links, language: language) + Self.relationEdges(relations, language: language)
    }

    init(
        entries: [BrowseEntry],
        relations: [ContextEdge],
        collectionEdges: [CollectionEdge],
        links: [AssetLink],
        language: AppLanguage
    ) {
        var nodes: [Node] = []
        var contextIDs = Set<String>()
        var assetIDs = Set<String>()
        var setIDs = Set<String>()
        for entry in entries {
            switch entry {
            case .context(let item):
                contextIDs.insert(item.id)
                nodes.append(Node(id: "c:\(item.id)", content: .context(item)))
            case .collection(let item):
                setIDs.insert(item.id)
                nodes.append(Node(id: "s:\(item.id)", content: .collection(item)))
            case .file(let node):
                assetIDs.insert(node.id)
                nodes.append(Node(id: "a:\(node.id)", content: .asset(node)))
            }
        }
        self.nodes = nodes
        let keptLinks = links.filter { contextIDs.contains($0.context.id) && assetIDs.contains($0.asset.id) }
        let keptRelations = relations.filter { contextIDs.contains($0.sourceID) && contextIDs.contains($0.targetID) }
        let keptSets = collectionEdges.filter { setIDs.contains($0.sourceID) && setIDs.contains($0.targetID) }
        edges = Self.linkEdges(keptLinks, language: language) + Self.relationEdges(keptRelations, language: language) + keptSets.map {
            Edge(id: "s:\($0.id)", sourceID: "s:\($0.sourceID)", targetID: "s:\($0.targetID)", label: language.pick(en: $0.label, tr: $0.labelTR), isRelation: true)
        }
    }

    private static func linkEdges(_ links: [AssetLink], language: AppLanguage) -> [Edge] {
        links.map {
            Edge(id: "l:\($0.id)", sourceID: "a:\($0.asset.id)", targetID: "c:\($0.context.id)", label: language.pick(en: $0.role.name, tr: $0.role.nameTR), isRelation: false)
        }
    }

    private static func relationEdges(_ relations: [ContextEdge], language: AppLanguage) -> [Edge] {
        relations.map {
            Edge(id: "r:\($0.id)", sourceID: "c:\($0.sourceID)", targetID: "c:\($0.targetID)", label: language.pick(en: $0.label, tr: $0.labelTR), isRelation: true)
        }
    }

    /// Changes only when nodes or edges are added or removed, not on renames.
    var signature: [String] { nodes.map(\.id) + edges.map(\.id) }
}

/// Force-directed layout in the unit square. Deterministic for the same input.
enum GraphLayout {
    static func layout(
        ids: [String],
        edges: [(String, String)],
        initial: [String: CGPoint] = [:],
        pinned: Set<String> = [],
        iterations: Int = 300
    ) -> [String: CGPoint] {
        guard !ids.isEmpty else { return [:] }
        let margin = 0.06
        var pos: [String: CGPoint] = [:]
        for (index, id) in ids.enumerated() {
            if let existing = initial[id] {
                pos[id] = existing
            } else {
                let angle = Double(index) / Double(ids.count) * 2 * .pi
                pos[id] = CGPoint(x: 0.5 + 0.35 * cos(angle), y: 0.5 + 0.35 * sin(angle))
            }
        }
        guard ids.count > 1 else { return [ids[0]: CGPoint(x: 0.5, y: 0.5)] }

        let known = Set(ids)
        let edges = edges.filter { known.contains($0.0) && known.contains($0.1) && $0.0 != $0.1 }
        let k = 0.75 * sqrt(1.0 / Double(ids.count))
        var temperature = 0.1

        for _ in 0..<iterations {
            var shift = Dictionary(uniqueKeysWithValues: ids.map { ($0, CGVector.zero) })

            for i in 0..<ids.count {
                for j in (i + 1)..<ids.count {
                    let a = ids[i], b = ids[j]
                    var dx = pos[a]!.x - pos[b]!.x
                    var dy = pos[a]!.y - pos[b]!.y
                    if dx == 0 && dy == 0 { dx = 0.001 * Double(i + 1); dy = 0.001 }
                    let distance = max(hypot(dx, dy), 0.001)
                    let force = k * k / distance
                    shift[a]!.dx += dx / distance * force
                    shift[a]!.dy += dy / distance * force
                    shift[b]!.dx -= dx / distance * force
                    shift[b]!.dy -= dy / distance * force
                }
            }

            for (a, b) in edges {
                let dx = pos[a]!.x - pos[b]!.x
                let dy = pos[a]!.y - pos[b]!.y
                let distance = max(hypot(dx, dy), 0.001)
                let force = distance * distance / k
                shift[a]!.dx -= dx / distance * force
                shift[a]!.dy -= dy / distance * force
                shift[b]!.dx += dx / distance * force
                shift[b]!.dy += dy / distance * force
            }

        for id in ids where !pinned.contains(id) {
            let s = shift[id]!
            let length = max(hypot(s.dx, s.dy), 0.0001)
            let step = min(length, temperature)
            pos[id] = CGPoint(
                x: min(max(pos[id]!.x + s.dx / length * step, margin), 1 - margin),
                y: min(max(pos[id]!.y + s.dy / length * step, margin), 1 - margin)
            )
        }
            temperature = max(temperature * 0.98, 0.002)
        }
        return pos
    }
}
