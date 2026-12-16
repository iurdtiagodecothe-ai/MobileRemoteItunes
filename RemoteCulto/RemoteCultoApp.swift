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
        if model.phase == .connected || model.phase == .reconnecting {
            MainTabs()
                .overlay(alignment: .top) {
                    VStack(spacing: 6) {
                        if model.phase == .reconnecting {
                            banner("Reconectando ao computador…", color: .orange)
                        }
                        if let notice = model.notice {
                            banner(notice, color: .red)
                        }
                    }
                    .padding(.top, 6)
                    .animation(.easeInOut, value: model.notice)
                }
        } else {
            ConnectView()
        }
    }

    private func banner(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(color.opacity(0.92), in: Capsule())
            .allowsHitTesting(false)
    }
}
