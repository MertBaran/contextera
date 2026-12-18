import SQLite3
import XCTest
@testable import Contextera

final class ContexteraTests: XCTestCase {

    // MARK: - Mocks

    private struct MockScanner: FolderScanning {
        let items: [ScannedItem]
        func scan(_ folder: URL, root: URL, progress: ScanProgress?) throws -> [ScannedItem] { items }
        func scanFolder(_ folder: URL, root: URL) throws -> [ScannedItem] { items }
        func isAvailable(_ root: URL) -> Bool { true }
    }

    private struct ThrowingScanner: FolderScanning {
        enum TestError: Error { case boom }
        func scan(_ folder: URL, root: URL, progress: ScanProgress?) throws -> [ScannedItem] { throw TestError.boom }
        func scanFolder(_ folder: URL, root: URL) throws -> [ScannedItem] { throw TestError.boom }
        func isAvailable(_ root: URL) -> Bool { true }
    }

    /// `/private` so it survives symlink resolution (`/tmp` → `/private/tmp`).
    private let root = URL(fileURLWithPath: "/private/tmp/root")

    private func item(_ name: String, _ kind: NodeKind = .file, fileID: String? = nil) -> ScannedItem {
        let url = root.appendingPathComponent(name)
        return ScannedItem(
            url: url,
            kind: kind,
            name: url.lastPathComponent,
            path: url.path,
            parentPath: url.deletingLastPathComponent().path,
            fileID: fileID,
            modifiedAt: nil,
            sizeBytes: kind == .file ? 10 : nil
        )
    }

    private func rootItem() -> ScannedItem {
        ScannedItem(url: root, kind: .folder, name: "root", path: root.path, parentPath: nil, fileID: "v:root", modifiedAt: nil, sizeBytes: nil)
    }

    private func node(_ nodes: [FileNode], named name: String) -> FileNode? {
        nodes.first { $0.name == name }
    }

    // MARK: - AppModel

    func test_refreshIndex_sortsFoldersFirst_thenByPath() async throws {
        let aFile = item("b.txt")
        let zFolder = item("zFolder", .folder)
        let aFolder = item("aFolder", .folder)

        // Intentionally unsorted input
        let model = AppModel(scanner: MockScanner(items: [rootItem(), aFile, zFolder, aFolder]), store: try AssetStore(url: nil))
        await model.addWorkspace(root)

        XCTAssertEqual(model.children(of: nil).map(\.name), ["aFolder", "zFolder", "b.txt"])
        XCTAssertEqual(model.children(of: nil).map(\.kind), [.folder, .folder, .file])
    }

    func test_folderNavigation_listsDirectChildren_andAncestry() async throws {
        let model = AppModel(
            scanner: MockScanner(items: [rootItem(), item("Notes", .folder), item("Notes/Kant", .folder), item("Notes/Kant/cpr.pdf"), item("todo.txt")]),
            store: try AssetStore(url: nil)
        )
        await model.addWorkspace(root)

        XCTAssertEqual(model.children(of: nil).map(\.name), ["Notes", "todo.txt"])
        let kant = try XCTUnwrap(model.index.byID.values.first { $0.name == "Kant" })
        XCTAssertEqual(model.children(of: kant.id).map(\.name), ["cpr.pdf"])
        XCTAssertEqual(model.ancestry(of: kant.id).map(\.name), ["root", "Notes", "Kant"])
        XCTAssertEqual(model.ancestry(of: nil).map(\.name), ["root"])
    }

    func test_start_withoutWorkspaces_leavesIndexEmpty() async throws {
        let model = AppModel(scanner: MockScanner(items: []), store: try AssetStore(url: nil))

        await model.start()

        XCTAssertTrue(model.workspaces.isEmpty)
        XCTAssertEqual(model.index.count, 0)
        XCTAssertNil(model.storeError)
    }

    func test_addWorkspace_whenScannerThrows_recordsError_andKeepsIndexEmpty() async throws {
        let model = AppModel(scanner: ThrowingScanner(), store: try AssetStore(url: nil))

        await model.addWorkspace(root)

        XCTAssertEqual(model.workspaces.count, 1)
        XCTAssertNotNil(model.workspaceErrors[model.workspaces[0].id])
        XCTAssertEqual(model.index.count, 0)
    }

    // MARK: - AssetStore

    func test_reconcile_keepsIdentity_whenFileIsRenamed() async throws {
        let store = try AssetStore(url: nil)
        let first = try await store.reconcile(root: root, items: [rootItem(), item("draft.pdf", fileID: "v:1")])
        let originalID = try XCTUnwrap(node(first, named: "draft.pdf")).id

        let second = try await store.reconcile(root: root, items: [rootItem(), item("final.pdf", fileID: "v:1")])

        XCTAssertEqual(node(second, named: "final.pdf")?.id, originalID)
        XCTAssertNil(node(second, named: "draft.pdf"))
    }

    func test_reconcile_keepsIdentity_whenSaveReplacesFile() async throws {
        let store = try AssetStore(url: nil)
        let first = try await store.reconcile(root: root, items: [rootItem(), item("notes.md", fileID: "v:1")])
        let originalID = try XCTUnwrap(node(first, named: "notes.md")).id

        // Atomic saves write a new file and swap it in, so the identifier changes but the path does not.
        let second = try await store.reconcile(root: root, items: [rootItem(), item("notes.md", fileID: "v:2")])

        let notes = try XCTUnwrap(node(second, named: "notes.md"))
        XCTAssertEqual(notes.id, originalID)
        XCTAssertFalse(notes.isMissing)
    }

    func test_reconcile_marksMissing_insteadOfDeleting_andRestoresSameAsset() async throws {
        let store = try AssetStore(url: nil)
        let first = try await store.reconcile(root: root, items: [rootItem(), item("photo.jpg", fileID: "v:1")])
        let originalID = try XCTUnwrap(node(first, named: "photo.jpg")).id

        let gone = try await store.reconcile(root: root, items: [rootItem()])
        let missing = try XCTUnwrap(node(gone, named: "photo.jpg"))
        XCTAssertTrue(missing.isMissing)
        XCTAssertEqual(missing.id, originalID)

        let back = try await store.reconcile(root: root, items: [rootItem(), item("Archive/photo.jpg", fileID: "v:1")])
        let restored = try XCTUnwrap(node(back, named: "photo.jpg"))
        XCTAssertFalse(restored.isMissing)
        XCTAssertEqual(restored.id, originalID)
        XCTAssertEqual(restored.path, root.appendingPathComponent("Archive/photo.jpg").path)
    }

    func test_reconcile_handlesHardLinksSharingAnIdentifier() async throws {
        let store = try AssetStore(url: nil)

        let nodes = try await store.reconcile(root: root, items: [rootItem(), item("a.txt", fileID: "v:1"), item("b.txt", fileID: "v:1")])

        XCTAssertNotNil(node(nodes, named: "a.txt"))
        XCTAssertNotNil(node(nodes, named: "b.txt"))
        XCTAssertNotEqual(node(nodes, named: "a.txt")?.id, node(nodes, named: "b.txt")?.id)
    }

    func test_reconcile_onlyMarksMissingUnderCurrentRoot() async throws {
        let store = try AssetStore(url: nil)
        let other = URL(fileURLWithPath: "/tmp/other")
        let otherFile = ScannedItem(url: other.appendingPathComponent("x.txt"), kind: .file, name: "x.txt", path: other.appendingPathComponent("x.txt").path, parentPath: other.path, fileID: "v:x", modifiedAt: nil, sizeBytes: 1)
        _ = try await store.reconcile(root: other, items: [otherFile])

        _ = try await store.reconcile(root: root, items: [rootItem()])

        let otherNodes = try await store.assets(under: other)
        XCTAssertEqual(otherNodes.first?.isMissing, false)
    }

    func test_settings_roundTrip() async throws {
        let store = try AssetStore(url: nil)
        let data = Data([1, 2, 3])

        try await store.setData(data, forKey: "rootBookmark")
        let read = try await store.data(forKey: "rootBookmark")
        XCTAssertEqual(read, data)

        try await store.setData(nil, forKey: "rootBookmark")
        let cleared = try await store.data(forKey: "rootBookmark")
        XCTAssertNil(cleared)
    }

    // MARK: - Contexts

    private func storeWithAsset(_ name: String = "draft.pdf") async throws -> (AssetStore, String) {
        let store = try AssetStore(url: nil)
        let nodes = try await store.reconcile(root: root, items: [rootItem(), item(name, fileID: "v:\(name)")])
        return (store, try XCTUnwrap(node(nodes, named: name)).id)
    }

    func test_archiveState_rules() {
        XCTAssertEqual(ArchiveState.of(links: []), .unlinked)
        XCTAssertEqual(ArchiveState.of(links: [(contextClosed: true, behavior: .follow)]), .archived)
        XCTAssertEqual(ArchiveState.of(links: [(contextClosed: true, behavior: .keep)]), .active)
        XCTAssertEqual(ArchiveState.of(links: [(contextClosed: false, behavior: .follow)]), .active)
        XCTAssertEqual(
            ArchiveState.of(links: [(contextClosed: true, behavior: .follow), (contextClosed: false, behavior: .follow)]),
            .active,
            "an asset stays active while any of its contexts is open"
        )
    }

    func test_createContext_startsInFirstStatusOfItsKind() async throws {
        let store = try AssetStore(url: nil)

        let problem = try await store.createContext(kindID: "kind.problem", title: "Lease is unsigned")
        let need = try await store.createContext(kindID: "kind.need", title: "Moving paperwork")

        XCTAssertEqual(problem.status.id, "status.problem.open")
        XCTAssertEqual(problem.kindName, "Problem")
        XCTAssertEqual(need.status.id, "status.need.active")
        let all = try await store.contexts()
        XCTAssertEqual(Set(all.map(\.id)), [problem.id, need.id])
    }

    // MARK: - Managing kinds, statuses, roles, relation types

    func test_customKind_getsDefaultStatuses_andCanBeUsed() async throws {
        let store = try AssetStore(url: nil)

        let kindID = try await store.createKind(name: "Reading", symbol: "book")
        let kinds = try await store.kinds()
        let kind = try XCTUnwrap(kinds.first { $0.id == kindID })
        XCTAssertEqual(kind.statuses.map(\.name), ["Open", "Closed"])
        XCTAssertEqual(kind.statuses.map(\.isClosed), [false, true])

        let context = try await store.createContext(kindID: kindID, title: "Being and Time")
        XCTAssertEqual(context.symbol, "book")
        XCTAssertEqual(context.status.name, "Open")

        try await store.updateKind(id: kindID, name: "Close reading", symbol: "book.closed", color: "#4FA3E0")
        let renamed = try await store.contexts().first { $0.id == context.id }
        XCTAssertEqual(renamed?.kindName, "Close reading")
    }

    func test_deleteKind_isRejected_whileInUse() async throws {
        let store = try AssetStore(url: nil)
        let kindID = try await store.createKind(name: "Reading", symbol: "book")
        let context = try await store.createContext(kindID: kindID, title: "Being and Time")

        await assertRejected { try await store.deleteKind(id: kindID) }

        try await store.deleteContext(id: context.id)
        try await store.deleteKind(id: kindID)
        let kinds = try await store.kinds()
        XCTAssertFalse(kinds.contains { $0.id == kindID })
    }

    func test_statuses_canBeAddedReorderedAndDeleted_withSafetyRules() async throws {
        let store = try AssetStore(url: nil)
        let kindID = try await store.createKind(name: "Reading", symbol: "book")
        try await store.addStatus(kindID: kindID, name: "Skimmed", isClosed: false)
        var statuses = try await store.statuses(ofKind: kindID)
        XCTAssertEqual(statuses.map(\.name), ["Open", "Closed", "Skimmed"])

        // The first status becomes the initial status of new contexts.
        try await store.reorderStatuses([statuses[2].id, statuses[0].id, statuses[1].id])
        statuses = try await store.statuses(ofKind: kindID)
        XCTAssertEqual(statuses.map(\.name), ["Skimmed", "Open", "Closed"])
        let context = try await store.createContext(kindID: kindID, title: "Ethics")
        XCTAssertEqual(context.status.name, "Skimmed")

        await assertRejected { try await store.deleteStatus(id: statuses[0].id) }

        try await store.deleteStatus(id: statuses[2].id)
        try await store.deleteContext(id: context.id)
        try await store.deleteStatus(id: statuses[0].id)
        await assertRejected("the last status of a kind must stay") { try await store.deleteStatus(id: statuses[1].id) }
    }

    func test_closingCustomStatus_archivesFollowRoles() async throws {
        let (store, assetID) = try await storeWithAsset()
        let kindID = try await store.createKind(name: "Reading", symbol: "book")
        var context = try await store.createContext(kindID: kindID, title: "Ethics")
        try await store.link(assetIDs: [assetID], to: context.id, role: "role.source")

        var statuses = try await store.statuses(ofKind: kindID)
        var status = try XCTUnwrap(statuses.first)
        status.isClosed = true
        try await store.updateStatus(status)

        var states = try await store.archiveStates()
        XCTAssertEqual(states[assetID], .archived)

        let contexts = try await store.contexts()
        context = try XCTUnwrap(contexts.first)
        try await store.addStatus(kindID: kindID, name: "Rereading", isClosed: false)
        statuses = try await store.statuses(ofKind: kindID)
        let reopened = try XCTUnwrap(statuses.first { !$0.isClosed })
        try await store.updateContext(id: context.id, title: context.title, statusID: reopened.id)
        states = try await store.archiveStates()
        XCTAssertEqual(states[assetID], .active)
    }

    func test_roles_canBeRenamedAndDeleted_unlessInUse() async throws {
        let (store, assetID) = try await storeWithAsset()
        var role = try await store.createRole(name: "Commentary", archiveBehavior: .follow)
        role.name = "Gloss"
        role.archiveBehavior = .keep
        try await store.updateRole(role)
        let roles = try await store.roles()
        XCTAssertTrue(roles.contains(role))

        let context = try await store.createContext(kindID: "kind.concept", title: "Dasein")
        try await store.link(assetIDs: [assetID], to: context.id, role: role.id)
        await assertRejected { try await store.deleteRole(id: role.id) }

        try await store.deleteContext(id: context.id)
        try await store.deleteRole(id: role.id)
        let remaining = try await store.roles()
        XCTAssertFalse(remaining.contains { $0.id == role.id })
    }

    func test_customRelationType_readsFromBothSides_andIsProtectedWhileInUse() async throws {
        let store = try AssetStore(url: nil)
        try await store.createRelationType(label: "refutes", inverseLabel: "is refuted by")
        let types = try await store.relationTypes()
        let type = try XCTUnwrap(types.first { $0.label == "refutes" })
        let a = try await store.createContext(kindID: "kind.thesis", title: "A")
        let b = try await store.createContext(kindID: "kind.thesis", title: "B")
        try await store.relate(a.id, typeID: type.id, b.id)

        let fromB = try await store.relations(of: b.id)
        XCTAssertEqual(fromB.map(\.label), ["is refuted by"])
        let edges = try await store.allRelations()
        XCTAssertEqual(edges.map(\.label), ["refutes"])

        await assertRejected { try await store.deleteRelationType(id: type.id) }
        try await store.unrelate(id: try XCTUnwrap(fromB.first).id)
        try await store.deleteRelationType(id: type.id)
    }

    func test_fileTree_nestsByParent_andLeavesFilesWithoutChildren() {
        func file(_ id: String, _ kind: NodeKind, parent: String?) -> FileNode {
            FileNode(id: id, url: root.appendingPathComponent(id), kind: kind, name: id, path: "/\(id)", modifiedAt: nil, sizeBytes: nil, parentID: parent)
        }
        let nodes = [
            file("root", .folder, parent: nil),
            file("Notes", .folder, parent: "root"),
            file("draft.txt", .file, parent: "root"),
            file("reading.md", .file, parent: "Notes")
        ]

        let index = FileIndex(nodes: Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) }), rootPath: "/root")

        XCTAssertEqual(index.children(of: "root").map(\.id), ["Notes", "draft.txt"])
        XCTAssertEqual(index.children(of: "Notes").map(\.id), ["reading.md"])
        XCTAssertTrue(index.children(of: "draft.txt").isEmpty)
        XCTAssertEqual(index.ancestry(of: "reading.md").map(\.id), ["root", "Notes", "reading.md"])
    }

    func test_graphLayout_isDeterministic_staysInBounds_andPullsLinkedNodesCloser() {
        let ids = ["a", "b", "c", "d"]
        let edges = [("a", "b")]

        let first = GraphLayout.layout(ids: ids, edges: edges)
        let second = GraphLayout.layout(ids: ids, edges: edges)

        XCTAssertEqual(first, second)
        for point in first.values {
            XCTAssertTrue((0...1).contains(point.x) && (0...1).contains(point.y))
        }
        func distance(_ p: String, _ q: String) -> Double { hypot(first[p]!.x - first[q]!.x, first[p]!.y - first[q]!.y) }
        XCTAssertLessThan(distance("a", "b"), distance("c", "d"))

        let pinned = GraphLayout.layout(ids: ["a", "b"], edges: [("a", "b")], initial: ["a": CGPoint(x: 0.2, y: 0.3)], pinned: ["a"])
        XCTAssertEqual(pinned["a"]!.x, 0.2, accuracy: 0.0001)
        XCTAssertEqual(pinned["a"]!.y, 0.3, accuracy: 0.0001)
    }

    func test_graphExploration_opensNeighbors_andRevealsItemsInPages() {
        let assets = ["a": (1...30).map { "file\($0)" }]
        let relations = [("a", "b")]
        let first = GraphExploration().opening("a", assets: assets, relations: relations)
        XCTAssertEqual(first.opened, ["a", "b"])
        XCTAssertEqual(first.revealed["a"], 24)
        XCTAssertEqual(first.visibleAssets(assets).count, 24)
        XCTAssertEqual(first.hiddenCount("a", assets: assets), 6)

        let second = first.opening("a", assets: assets, relations: relations)
        XCTAssertEqual(second.revealed["a"], 30)
        XCTAssertEqual(second.hiddenCount("a", assets: assets), 0)
        XCTAssertEqual(second.visibleAssets(assets), Set(assets["a"]!))
    }

    private func assertRejected(_ message: String = "expected the store to reject this", _ body: () async throws -> Void,
                                file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await body()
            XCTFail(message, file: file, line: line)
        } catch AssetStoreError.rejected {
        } catch {
            XCTFail("unexpected error: \(error)", file: file, line: line)
        }
    }

    func test_resolvingContext_archivesFollowRoles_butKeepsKeepRoles() async throws {
        let (store, draftID) = try await storeWithAsset("draft.pdf")
        let output = try await store.reconcile(root: root, items: [rootItem(), item("draft.pdf", fileID: "v:draft.pdf"), item("signed.pdf", fileID: "v:signed")])
        let signedID = try XCTUnwrap(node(output, named: "signed.pdf")).id

        let problem = try await store.createContext(kindID: "kind.problem", title: "Lease is unsigned")
        try await store.link(assetIDs: [draftID], to: problem.id, role: "role.draft")
        try await store.link(assetIDs: [signedID], to: problem.id, role: "role.output")

        var states = try await store.archiveStates()
        XCTAssertEqual(states[draftID], .active)
        XCTAssertEqual(states[signedID], .active)

        try await store.updateContext(id: problem.id, title: problem.title, statusID: "status.problem.resolved")

        states = try await store.archiveStates()
        XCTAssertEqual(states[draftID], .archived)
        XCTAssertEqual(states[signedID], .active)
    }

    func test_link_isIdempotent_andUnlinkRemovesIt() async throws {
        let (store, assetID) = try await storeWithAsset()
        let context = try await store.createContext(kindID: "kind.question", title: "Which database?")

        try await store.link(assetIDs: [assetID], to: context.id, role: "role.source")
        try await store.link(assetIDs: [assetID], to: context.id, role: "role.source")
        var links = try await store.links(inContext: context.id)
        XCTAssertEqual(links.count, 1)
        XCTAssertEqual(links.first?.role.name, "Source")

        let fromAsset = try await store.links(ofAsset: assetID)
        XCTAssertEqual(fromAsset.map(\.context.id), [context.id])

        try await store.unlink(id: try XCTUnwrap(links.first).id)
        links = try await store.links(inContext: context.id)
        XCTAssertTrue(links.isEmpty)
    }

    func test_relations_readFromBothSides() async throws {
        let store = try AssetStore(url: nil)
        let frankfurt = try await store.createContext(kindID: "kind.thesis", title: "Frankfurt cases")
        let pap = try await store.createContext(kindID: "kind.thesis", title: "Principle of alternate possibilities")

        try await store.relate(frankfurt.id, typeID: "rel.objectsTo", pap.id)

        let fromSource = try await store.relations(of: frankfurt.id)
        XCTAssertEqual(fromSource.map(\.label), ["objects to"])
        XCTAssertEqual(fromSource.first?.other.id, pap.id)

        let fromTarget = try await store.relations(of: pap.id)
        XCTAssertEqual(fromTarget.map(\.label), ["is objected to by"])
        XCTAssertEqual(fromTarget.first?.other.id, frankfurt.id)
    }

    func test_deleteContext_removesItsLinksRelationsAndMetadata_butNotAssets() async throws {
        let (store, assetID) = try await storeWithAsset()
        let doomed = try await store.createContext(kindID: "kind.problem", title: "Doomed")
        let other = try await store.createContext(kindID: "kind.need", title: "Other")
        try await store.link(assetIDs: [assetID], to: doomed.id, role: "role.source")
        try await store.relate(doomed.id, typeID: "rel.arisesFrom", other.id)
        try await store.setMetadata(.context, doomed.id, key: "deadline", value: "2027-01-01")

        try await store.deleteContext(id: doomed.id)

        let links = try await store.links(ofAsset: assetID)
        let relations = try await store.relations(of: other.id)
        let metadata = try await store.metadata(.context, doomed.id)
        let assets = try await store.assets(under: root)
        XCTAssertTrue(links.isEmpty)
        XCTAssertTrue(relations.isEmpty)
        XCTAssertTrue(metadata.isEmpty)
        XCTAssertNotNil(node(assets, named: "draft.pdf"))
    }

    func test_metadata_upsertsAndRemoves() async throws {
        let (store, assetID) = try await storeWithAsset()

        try await store.setMetadata(.asset, assetID, key: "page", value: "14")
        try await store.setMetadata(.asset, assetID, key: "page", value: "15")
        try await store.setMetadata(.asset, assetID, key: "author", value: "Kant")
        var entries = try await store.metadata(.asset, assetID)
        XCTAssertEqual(entries, [MetadataEntry(key: "author", value: "Kant"), MetadataEntry(key: "page", value: "15")])

        try await store.setMetadata(.asset, assetID, key: "page", value: nil)
        entries = try await store.metadata(.asset, assetID)
        XCTAssertEqual(entries.map(\.key), ["author"])
    }

    func test_roles_haveBuiltIns_andRejectDuplicateNames() async throws {
        let store = try AssetStore(url: nil)

        let builtIns = try await store.roles()
        XCTAssertEqual(Set(builtIns.map(\.name)), ["Source", "Draft", "Reference", "Output", "Evidence"])

        let commentary = try await store.createRole(name: "Commentary", archiveBehavior: .keep)
        let roles = try await store.roles()
        XCTAssertTrue(roles.contains(commentary))

        do {
            _ = try await store.createRole(name: "commentary", archiveBehavior: .follow)
            XCTFail("role names should be unique regardless of case")
        } catch {}
    }

    func test_migration_runsOnce_whenReopened() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
        }

        do {
            let first = try AssetStore(url: url)
            _ = try await first.createContext(kindID: "kind.concept", title: "Dasein")
        }
        let reopened = try AssetStore(url: url)

        let roles = try await reopened.roles()
        let kinds = try await reopened.kinds()
        let contexts = try await reopened.contexts()
        XCTAssertEqual(roles.count, 5)
        XCTAssertEqual(kinds.count, 5)
        XCTAssertEqual(contexts.map(\.title), ["Dasein"])
    }

    // MARK: - Real filesystem

    func test_scanAndReconcile_keepsIdentity_acrossRealRename() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let original = dir.appendingPathComponent("draft.txt")
        try Data("hello".utf8).write(to: original)

        let scanner = DefaultFolderScanner()
        let store = try AssetStore(url: nil)

        let firstScan = try scanner.scan(root: dir)
        XCTAssertNotNil(firstScan.first { $0.name == "draft.txt" }?.fileID, "scanner should produce a stable file identifier")
        let first = try await store.reconcile(root: dir, items: firstScan)
        let originalID = try XCTUnwrap(node(first, named: "draft.txt")).id

        let subfolder = dir.appendingPathComponent("Done", isDirectory: true)
        try fm.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try fm.moveItem(at: original, to: subfolder.appendingPathComponent("final.txt"))

        let second = try await store.reconcile(root: dir, items: try scanner.scan(root: dir))
        let moved = try XCTUnwrap(node(second, named: "final.txt"))
        XCTAssertEqual(moved.id, originalID)
        XCTAssertFalse(moved.isMissing)
    }

    func test_bilingual_copiesTheEmptySide_andBuiltinsHaveTurkish() async throws {
        XCTAssertEqual(Bilingual.make(en: "Problem", tr: "")?.tr, "Problem")
        XCTAssertEqual(Bilingual.make(en: "", tr: "Sorun")?.en, "Sorun")
        XCTAssertNil(Bilingual.make(en: "  ", tr: ""))

        let store = try AssetStore(url: nil)
        let kinds = try await store.kinds()
        let problem = try XCTUnwrap(kinds.first { $0.id == "kind.problem" })
        XCTAssertEqual(problem.name, "Problem")
        XCTAssertEqual(problem.nameTR, "Sorun")
        let open = try XCTUnwrap(problem.statuses.first { $0.id == "status.problem.open" })
        XCTAssertEqual(open.nameTR, "Açık")
        let types = try await store.relationTypes()
        let arises = try XCTUnwrap(types.first { $0.id == "rel.arisesFrom" })
        XCTAssertEqual(arises.labelTR, "kaynaklanır")
        XCTAssertEqual(arises.inverseLabelTR, "yol açar")

        let id = try await store.createKind(name: "", nameTR: "Okuma", symbol: "book")
        let created = try await store.kinds()
        let kind = try XCTUnwrap(created.first { $0.id == id })
        XCTAssertEqual(kind.name, "Okuma")
        XCTAssertEqual(kind.nameTR, "Okuma")
        XCTAssertEqual(kind.statuses.map(\.nameTR), ["Açık", "Kapalı"])
        XCTAssertEqual(L10n.missingTranslations, [])
    }

    func test_languageFollowsTheFirstSupportedSystemLanguage() {
        XCTAssertEqual(AppLanguage.resolve(["tr-TR", "en-US"]), .tr)
        XCTAssertEqual(AppLanguage.resolve(["en-GB", "tr"]), .en)
        XCTAssertEqual(AppLanguage.resolve(["de-DE", "tr_TR"]), .tr)
        XCTAssertEqual(AppLanguage.resolve(["de-DE"]), .en)
        XCTAssertEqual(AppLanguage.resolve([]), .en)
        XCTAssertEqual(AppLanguage.definitionLanguages(preferred: ["tr-TR", "en-US"], interface: .tr), [.en])
        XCTAssertEqual(AppLanguage.definitionLanguages(preferred: ["en", "tr", "de"], interface: .en), [.tr])
        XCTAssertEqual(AppLanguage.definitionLanguages(preferred: ["tr"], interface: .tr), [])
        XCTAssertEqual(AppLanguage.definitionLanguages(preferred: ["de", "fr"], interface: .en), [])
        XCTAssertFalse(AppLanguage.en.hasText(en: "  ", tr: "Sorun"))
        XCTAssertTrue(AppLanguage.tr.hasText(en: "", tr: "Sorun"))
        XCTAssertEqual(FeatureValues.filteredNumber("12a.3b"), "12.3")
        XCTAssertEqual(FeatureValues.filteredNumber("-4,5x"), "-4.5")
        XCTAssertEqual(FeatureValues.filteredNumber("1.2.3"), "1.23")
    }

    func test_featureTemplate_canBeSelected_onAContext_andRemovedWithIt() async throws {
        let store = try AssetStore(url: nil)
        let templateID = try await store.createFeatureTemplate(name: "Reading", nameTR: "")
        let created = try await store.featureTemplates()
        var template = try XCTUnwrap(created.first { $0.id == templateID })
        XCTAssertEqual(template.nameTR, "Reading")
        let optionID = UUID().uuidString
        template.fields = [
            FeatureField(id: UUID().uuidString, title: "Shelf", type: .text),
            FeatureField(
                id: UUID().uuidString, title: "Pace", type: .list,
                options: [FeatureOption(id: optionID, label: "Slow")]
            )
        ]
        try await store.saveFeatureTemplate(template)
        let savedList = try await store.featureTemplates()
        let saved = try XCTUnwrap(savedList.first { $0.id == templateID })
        XCTAssertEqual(saved.fields.map(\.title), ["Shelf", "Pace"])

        let context = try await store.createContext(kindID: "kind.problem", title: "Being and Time")
        try await store.assignFeatureTemplate(templateID, to: .context, ownerID: context.id)
        let shelf = try XCTUnwrap(saved.fields.first { $0.title == "Shelf" })
        try await store.setFeatureValues([shelf.id: "A1"], owner: .context, ownerID: context.id, templateID: templateID)
        let assigned = try await store.featureAssignments(.context, context.id)
        XCTAssertEqual(assigned.first?.values[shelf.id], "A1")

        await assertRejected { try await store.deleteFeatureTemplate(id: templateID) }
        let places = try await store.featureTemplatePlacements(templateID)
        XCTAssertEqual(places.map(\.ownerID), [context.id])
        let fieldPlaces = try await store.featureFieldPlacements(shelf.id)
        XCTAssertEqual(fieldPlaces.map(\.value), ["A1"])
        try await store.deleteContext(id: context.id)
        let gone = try await store.featureAssignments(.context, context.id)
        XCTAssertTrue(gone.isEmpty)
        try await store.deleteFeatureTemplate(id: templateID)
    }

    func test_set_nests_holdsContent_andContextCanContainContext() async throws {
        let store = try AssetStore(url: nil)
        let outer = try await store.createCollection(name: "Reading", description: "Books", parentID: nil)
        let inner = try await store.createCollection(name: "Shelf", description: "", parentID: outer.id)
        let parent = try await store.createContext(kindID: "kind.problem", title: "Being")
        let child = try await store.createContext(kindID: "kind.problem", title: "Time", parentID: parent.id)
        XCTAssertEqual(child.parentID, parent.id)
        await assertRejected { try await store.setContextParent(id: parent.id, parentID: child.id) }

        let nodes = try await store.reconcile(root: root, items: [rootItem(), item("a.pdf", fileID: "v:a"), item("b.pdf", fileID: "v:b")])
        let fileA = try XCTUnwrap(node(nodes, named: "a.pdf"))
        let fileB = try XCTUnwrap(node(nodes, named: "b.pdf"))
        try await store.addCollectionMembers(collectionID: inner.id, contexts: [parent.id], assets: [fileA.id])
        let members = try await store.collectionMembers()
        XCTAssertTrue(members.contains { $0.kind == .context && $0.memberID == parent.id })
        XCTAssertTrue(members.contains { $0.kind == .asset && $0.memberID == fileA.id })

        try await store.relateCollections(outer.id, typeID: "rel.relatedTo", inner.id)
        let edges = try await store.collectionRelations()
        XCTAssertEqual(edges.count, 1)
        try await store.relateAssets(fileA.id, typeID: "rel.relatedTo", fileB.id)
        let relations = try await store.assetRelations(of: fileA.id)
        XCTAssertEqual(relations.map(\.otherName), ["b.pdf"])

        try await store.deleteCollection(id: outer.id)
        let left = try await store.collections()
        XCTAssertEqual(left.map(\.id), [inner.id])
        XCTAssertNil(left.first?.parentID)
    }

    func test_backForward_andReveal_restoreTheFolder() async throws {
        let model = AppModel(
            scanner: MockScanner(items: [rootItem(), item("Notes", .folder), item("Notes/cpr.pdf")]),
            store: try AssetStore(url: nil)
        )
        await model.addWorkspace(root)
        let notes = try XCTUnwrap(model.index.byID.values.first { $0.name == "Notes" })
        let file = try XCTUnwrap(model.index.byID.values.first { $0.name == "cpr.pdf" })
        model.openFolder(notes.id)
        XCTAssertTrue(model.canGoBack)
        model.goBack()
        XCTAssertNil(model.browseFolderID)
        XCTAssertTrue(model.canGoForward)
        model.goForward()
        XCTAssertEqual(model.browseFolderID, notes.id)
        model.goBack()
        await model.revealAsset(file.id)
        XCTAssertEqual(model.browseFolderID, notes.id)
        XCTAssertEqual(model.pendingSelection, [file.id])
    }

    func test_includeContents_keepsAChildsOwnTemplateAndValues_andNewFieldsAppear() async throws {
        let store = try AssetStore(url: nil)
        let nodes = try await store.reconcile(root: root, items: [rootItem(), item("Box", .folder), item("Box/page.txt")])
        let box = try XCTUnwrap(node(nodes, named: "Box"))
        let page = try XCTUnwrap(node(nodes, named: "page.txt"))

        let ownID = try await store.createFeatureTemplate(name: "Own", nameTR: "")
        let ownList = try await store.featureTemplates()
        var own = try XCTUnwrap(ownList.first { $0.id == ownID })
        let ownField = UUID().uuidString
        own.fields = [FeatureField(id: ownField, title: "Mark", type: .text)]
        try await store.saveFeatureTemplate(own)
        try await store.assignFeatureTemplate(ownID, to: .asset, ownerID: page.id)
        try await store.setFeatureValues([ownField: "kept"], owner: .asset, ownerID: page.id, templateID: ownID)

        let parentID = try await store.createFeatureTemplate(name: "Parent", nameTR: "")
        let parentList = try await store.featureTemplates()
        var parent = try XCTUnwrap(parentList.first { $0.id == parentID })
        let field = UUID().uuidString
        parent.fields = [FeatureField(id: field, title: "Shelf", type: .text)]
        try await store.saveFeatureTemplate(parent)
        try await store.assignFeatureTemplate(parentID, to: .asset, ownerID: box.id, includesContents: true)
        try await store.setFeatureValues([field: "A"], owner: .asset, ownerID: box.id, templateID: parentID)
        try await store.spreadFeatureTemplate(parentID, from: box.id, to: [page.id])

        let pageRows = try await store.featureAssignments(.asset, page.id)
        XCTAssertEqual(pageRows.first { $0.templateID == ownID }?.values[ownField], "kept")
        XCTAssertEqual(pageRows.first { $0.templateID == parentID }?.values[field], "A")

        try await store.setFeatureValues([field: "child"], owner: .asset, ownerID: page.id, templateID: parentID)
        try await store.setFeatureValues([field: "parent-again"], owner: .asset, ownerID: box.id, templateID: parentID)
        try await store.spreadFeatureTemplate(parentID, from: box.id, to: [page.id])
        let again = try await store.featureAssignments(.asset, page.id)
        XCTAssertEqual(again.first { $0.templateID == parentID }?.values[field], "child")

        let extra = UUID().uuidString
        parent.fields.append(FeatureField(id: extra, title: "Note", type: .text))
        try await store.saveFeatureTemplate(parent)
        let updatedList = try await store.featureTemplates()
        let updated = try XCTUnwrap(updatedList.first { $0.id == parentID })
        XCTAssertEqual(updated.fields.map(\.title), ["Shelf", "Note"])
        try await store.setFeatureValues([extra: "fresh"], owner: .asset, ownerID: box.id, templateID: parentID)
        try await store.spreadFeatureTemplate(parentID, from: box.id, to: [page.id])
        let withNew = try await store.featureAssignments(.asset, page.id)
        XCTAssertEqual(withNew.first { $0.templateID == parentID }?.values[extra], "fresh")
        XCTAssertEqual(withNew.first { $0.templateID == parentID }?.values[field], "child")
        XCTAssertEqual(withNew.first { $0.templateID == parentID }?.includesContents, false)
        let boxRows = try await store.featureAssignments(.asset, box.id)
        XCTAssertEqual(boxRows.first { $0.templateID == parentID }?.includesContents, true)

        try await store.setFeatureIncludesContents(false, owner: .asset, ownerID: box.id)
        let cleared = try await store.featureAssignments(.asset, box.id)
        XCTAssertEqual(cleared.first?.includesContents, false)
        let still = try await store.featureAssignments(.asset, page.id)
        XCTAssertEqual(Set(still.map(\.templateID)), Set([ownID, parentID]))
    }

    func test_searchAssets_staysInsideWorkspaces_andCanUseASetOrContext() async throws {
        let store = try AssetStore(url: nil)
        let nodes = try await store.reconcile(root: root, items: [rootItem(), item("cpr.pdf"), item("notes.txt")])
        let file = try XCTUnwrap(node(nodes, named: "cpr.pdf"))
        let other = try XCTUnwrap(node(nodes, named: "notes.txt"))
        let found = try await store.searchAssets(name: "cpr", roots: [root.path], collectionID: nil, contextID: nil, excluding: nil)
        XCTAssertEqual(found.map(\.id), [file.id])
        let outside = try await store.searchAssets(name: "cpr", roots: ["/private/tmp/elsewhere"], collectionID: nil, contextID: nil, excluding: nil)
        XCTAssertTrue(outside.isEmpty)

        let set = try await store.createCollection(name: "Shelf", description: "", parentID: nil)
        try await store.addCollectionMembers(collectionID: set.id, contexts: [], assets: [other.id])
        let inSet = try await store.searchAssets(name: "", roots: [], collectionID: set.id, contextID: nil, excluding: nil)
        XCTAssertEqual(inSet.map(\.id), [other.id])

        let context = try await store.createContext(kindID: "kind.problem", title: "Reading")
        try await store.link(assetIDs: [file.id], to: context.id, role: "role.source")
        let inContext = try await store.searchAssets(name: "cpr", roots: [], collectionID: nil, contextID: context.id, excluding: nil)
        XCTAssertEqual(inContext.map(\.id), [file.id])

        try await store.relateAssets(file.id, typeID: "rel.relatedTo", other.id, note: "see chapter")
        let relations = try await store.assetRelations(of: file.id)
        XCTAssertEqual(relations.first?.note, "see chapter")
        let inverse = try await store.assetRelations(of: other.id)
        XCTAssertEqual(inverse.first?.note, "see chapter")
    }

    func test_searchAndTitles_treatSQLTextAsPlainValues() async throws {
        let store = try AssetStore(url: nil)
        let nodes = try await store.reconcile(root: root, items: [rootItem(), item("cpr.pdf"), item("notes.txt")])
        let file = try XCTUnwrap(node(nodes, named: "cpr.pdf"))

        let injection = try await store.searchAssets(
            name: "%' OR 1=1 --",
            roots: [root.path],
            collectionID: nil,
            contextID: nil,
            excluding: nil
        )
        XCTAssertTrue(injection.isEmpty)

        let wildcard = try await store.searchAssets(
            name: "%",
            roots: [root.path],
            collectionID: nil,
            contextID: nil,
            excluding: nil
        )
        XCTAssertTrue(wildcard.isEmpty)

        let title = "Reading'); DROP TABLE context; --"
        let created = try await store.createContext(kindID: "kind.problem", title: title)
        let contexts = try await store.contexts()
        XCTAssertEqual(contexts.map(\.title), [title])
        XCTAssertEqual(created.title, title)

        let stillThere = try await store.searchAssets(
            name: "cpr",
            roots: [root.path],
            collectionID: nil,
            contextID: nil,
            excluding: nil
        )
        XCTAssertEqual(stillThere.map(\.id), [file.id])
    }

    func test_relateAssets_bumpsRevision_soTheInspectorRefetches() async throws {
        let store = try AssetStore(url: nil)
        let nodes = try await store.reconcile(root: root, items: [rootItem(), item("cpr.pdf"), item("notes.txt")])
        let file = try XCTUnwrap(node(nodes, named: "cpr.pdf"))
        let other = try XCTUnwrap(node(nodes, named: "notes.txt"))
        let contexts = ContextsModel(store: store)
        let before = contexts.revision
        await contexts.relateAssets(file.id, typeID: "rel.relatedTo", to: other.id, note: "see chapter")
        XCTAssertEqual(contexts.revision, before + 1)
        let relations = try await store.assetRelations(of: file.id)
        XCTAssertEqual(relations.first?.note, "see chapter")
    }

    func test_schemaMigration_keepsExistingRows() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("contextera-\(UUID().uuidString).sqlite")
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + "-wal"))
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + "-shm"))
        }
        do {
            let store = try AssetStore(url: url)
            _ = try await store.reconcile(root: root, items: [rootItem(), item("kept.pdf", fileID: "v:kept")])
            let version = try await store.schemaVersion()
            XCTAssertEqual(version, 7)
        }
        let again = try AssetStore(url: url)
        let reopened = try await again.schemaVersion()
        XCTAssertEqual(reopened, 7)
        let kept = try await again.assets(under: root)
        XCTAssertTrue(kept.contains { $0.name == "kept.pdf" })
    }
}
