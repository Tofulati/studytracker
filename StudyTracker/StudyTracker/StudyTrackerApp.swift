import SwiftUI

/// Menu-bar entry point: timer title and in-panel session controls.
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
    }
}
