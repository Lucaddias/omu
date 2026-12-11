import SwiftUI

@main
struct OmuIOSApp: App {
    @State private var store = OmuIOSStore()

    var body: some Scene {
        WindowGroup {
            OmuIOSRootView(store: store)
        }
    }
}
