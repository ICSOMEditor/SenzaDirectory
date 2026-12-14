//
//  SenzaDirectoryApp.swift
//  SenzaDirectory
//
//  Created by icsom on 12/14/26.
//

import SwiftUI
import SwiftData

@main
struct SenzaDirectoryApp: App {
    var sharedModelContainer: ModelContainer = {
        do {
            return try SenzaSchema.makeContainer()
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)
    }
}
