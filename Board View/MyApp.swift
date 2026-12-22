import SwiftUI

@main
struct BoardViewApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .tint(Theme.mint)
        }
    }
}
