//
//  ContexteraApp.swift
//  Contextera
//
//  Created by Mert Baran on 14.12.2025.
//

import AppKit
import SwiftUI

@main
struct ContexteraApp: App {
    @NSApplicationDelegateAdaptor(ContexteraApplicationDelegate.self) private var appDelegate
    @ObservedObject private var model = AppModel.launchModel

    init() {
        IntentRuntime.shared.attach(AppModel.launchModel)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .environmentObject(model.contextState)
                .environmentObject(model.collectionState)
                .environmentObject(model.features)
        }
        .defaultSize(width: 1180, height: 780)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(model.t(.aboutApplication)) {
                    var options: [NSApplication.AboutPanelOptionKey: Any] = [.applicationName: "contextera"]
                    if let icon = ContexteraApplicationDelegate.packagedIcon {
                        options[.applicationIcon] = icon
                    }
                    NSApplication.shared.orderFrontStandardAboutPanel(options: options)
                }
            }
        }

        WindowGroup(id: "definitions") {
            NavigationStack {
                ManageView(model: model)
                    .navigationTitle(model.t(.definitions))
                    .tint(Theme.accent)
                    .environmentObject(model.contextState)
                    .environmentObject(model.collectionState)
                    .environmentObject(model.features)
            }
        }
        .defaultSize(width: 900, height: 680)
        .windowResizability(.contentMinSize)

        Settings {
            UserSettingsView(model: model).tint(Theme.accent)
        }
        .defaultSize(width: 520, height: 320)
        .windowResizability(.contentMinSize)
    }
}

/// Local builds can retain a LaunchServices placeholder after the first icon is added.
/// Use the signed bundle's actual icon for the running application's Dock/About identity.
final class ContexteraApplicationDelegate: NSObject, NSApplicationDelegate {
    static var packagedIcon: NSImage? {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") else { return nil }
        return NSImage(contentsOf: url)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let icon = Self.packagedIcon { NSApplication.shared.applicationIconImage = icon }
    }
}
