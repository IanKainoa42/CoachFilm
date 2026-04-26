import SwiftUI

@main
struct CoachFilmApp: App {
    var body: some Scene {
        WindowGroup {
            FilmRoomView()
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}
