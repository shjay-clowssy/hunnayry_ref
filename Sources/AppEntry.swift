import SwiftUI

@main
struct HunnyariFridgeApp: App {
    @StateObject private var store = FridgeStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}
