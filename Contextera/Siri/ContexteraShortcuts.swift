import AppIntents

/// Spoken phrases. The system allows ten shortcuts; the rest of the intents stay available in the Shortcuts app.
/// A new phrase belongs here only when it should work without opening Shortcuts.
@available(macOS 27.0, *)
struct ContexteraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenContextIntent(),
            phrases: [
                "Open a context in \(.applicationName)",
                "Open context in \(.applicationName)",
                "Open \(\.$target) in \(.applicationName)",
                "\(\.$target) bağlamını \(.applicationName) içinde aç",
                "\(.applicationName) içinde bağlam aç",
            ],
            shortTitle: "Open Context",
            systemImageName: "lightbulb",
            parameterPresentation: ParameterPresentation(
                for: \.$target,
                summary: Summary("Open \(\.$target)"),
                optionsCollections: {
                    AppShortcutOptionsCollection(ContextQuery(), title: "Contexts", systemImageName: "lightbulb")
                }
            )
        )
        AppShortcut(
            intent: OpenCollectionIntent(),
            phrases: [
                "Open a set in \(.applicationName)",
                "\(\.$target) setini \(.applicationName) içinde aç",
            ],
            shortTitle: "Open Set",
            systemImageName: "square.stack.3d.up",
            parameterPresentation: ParameterPresentation(
                for: \.$target,
                summary: Summary("Open \(\.$target)"),
                optionsCollections: {
                    AppShortcutOptionsCollection(CollectionQuery(), title: "Sets", systemImageName: "square.stack.3d.up")
                }
            )
        )
        AppShortcut(
            intent: OpenWorkspaceIntent(),
            phrases: [
                "Open a workspace in \(.applicationName)",
                "\(\.$target) çalışma alanını \(.applicationName) içinde aç",
            ],
            shortTitle: "Open Workspace",
            systemImageName: "folder"
        )
        AppShortcut(
            intent: FindAssetIntent(),
            phrases: [
                "Find a file in \(.applicationName)",
                "\(.applicationName) içinde dosya bul",
            ],
            shortTitle: "Find File",
            systemImageName: "doc.text.magnifyingglass"
        )
        AppShortcut(
            intent: CreateContextIntent(),
            phrases: [
                "Create a context in \(.applicationName)",
                "Create a new context in \(.applicationName)",
                "\(.applicationName) içinde bağlam oluştur",
                "\(.applicationName) içinde yeni bağlam oluştur",
            ],
            shortTitle: "Create Context",
            systemImageName: "plus"
        )
        AppShortcut(
            intent: CreateCollectionIntent(),
            phrases: [
                "Create a set in \(.applicationName)",
                "\(.applicationName) içinde set oluştur",
            ],
            shortTitle: "Create Set",
            systemImageName: "plus.square.on.square"
        )
        AppShortcut(
            intent: SwitchViewIntent(),
            phrases: [
                "Switch the view in \(.applicationName)",
                "\(.applicationName) görünümünü değiştir",
            ],
            shortTitle: "Switch View",
            systemImageName: "rectangle.3.group"
        )
        AppShortcut(
            intent: LinkAssetIntent(),
            phrases: [
                "Link a file in \(.applicationName)",
                "\(.applicationName) içinde dosyayı bağlama bağla",
            ],
            shortTitle: "Link File",
            systemImageName: "link"
        )
        AppShortcut(
            intent: AddToCollectionIntent(),
            phrases: [
                "Add an item to a set in \(.applicationName)",
                "\(.applicationName) içinde sete ekle",
            ],
            shortTitle: "Add to Set",
            systemImageName: "tray.and.arrow.down"
        )
        AppShortcut(
            intent: OpenAssetIntent(),
            phrases: [
                "Open a file in \(.applicationName)",
                "\(\.$target) dosyasını \(.applicationName) içinde aç",
            ],
            shortTitle: "Open File",
            systemImageName: "doc"
        )
    }
}
