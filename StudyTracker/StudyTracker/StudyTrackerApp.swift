import AppKit
import SwiftUI

/// Menu-bar entry point: timer title, session panel, start-session window.
@main
struct StudyTrackerApp: App {
    @State private var model = AppModel.live()

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(model: model)
                .task {
                    await model.bootstrap()
                }
        } label: {
            Text(model.menuBarTitle)
        }
        .menuBarExtraStyle(.window)

        Window("Start Session", id: AppWindowID.startSession) {
            StartSessionView(model: model)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}
