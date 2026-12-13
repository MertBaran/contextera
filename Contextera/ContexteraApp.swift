//
//  ContexteraApp.swift
//  Contextera
//
//  Created by Mert Baran on 14.12.2025.
//

import SwiftUI

@main
struct ContexteraApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .environmentObject(model.contextState)
                .environmentObject(model.collectionState)
                .environmentObject(model.features)
        }
        .defaultSize(width: 1180, height: 780)
        .windowResizability(.contentMinSize)

        WindowGroup(id: "definitions") {
            NavigationStack {
                ManageView(model: model)
                    .navigationTitle(model.t(.definitions))
                    .environmentObject(model.contextState)
                    .environmentObject(model.collectionState)
                    .environmentObject(model.features)
            }
        }
        .defaultSize(width: 900, height: 680)
        .windowResizability(.contentMinSize)

        Settings {
            UserSettingsView(model: model)
        }
        .defaultSize(width: 520, height: 320)
        .windowResizability(.contentMinSize)
    }
}
