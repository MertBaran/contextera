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
        }
        .defaultSize(width: 1180, height: 780)

        Settings {
            ManageView(model: model)
        }
        .defaultSize(width: 900, height: 680)
    }
}
