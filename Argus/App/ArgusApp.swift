//
//  ArgusApp.swift
//  Argus
//
//  Created by Edmund Afunyah on 9/16/26.
//
// This file is the starting point of the Argus app. The `@main` attribute tells iOS that this struct is
// where the program begins. It conforms to SwiftUI's `App` protocol, whose `body` describes the app's
// scenes; here there is a single window (`WindowGroup`) that shows `MainTabView`, the four-tab layout
// that holds every screen. Before any screen is created, the initializer registers the bundled
// Poppins font files, so that every view can use the custom font from the moment it first appears.
//

import SwiftUI

/// Application entry point. Register bundled fonts before any screen is created.
@main
struct ArgusApp: App {
    init() { AppFonts.registerFonts() }

    var body: some Scene {
        WindowGroup {
            MainTabView()
        }
    }
}
