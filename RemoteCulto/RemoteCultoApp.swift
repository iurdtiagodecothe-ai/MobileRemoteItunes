import SwiftUI

@main
struct RemoteCultoApp: App {
    @State private var model = RemoteModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .task { await model.start() }
        }
    }
}

struct RootView: View {
    @Environment(RemoteModel.self) private var model

    var body: some View {
        if model.phase == .connected {
            MainTabs()
        } else {
            ConnectView()
        }
    }
}
