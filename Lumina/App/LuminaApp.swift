import SwiftUI

@main
struct LuminaApp: App {
    @State private var model: AppModel?
    @State private var startupError: String?
    private let router = AppRouter.shared

    init() {
        do { _model = State(initialValue: AppModel(deps: try DependencyContainer.make())) }
        catch { _startupError = State(initialValue: error.localizedDescription) }
        BackgroundTaskService.register(model: _model.wrappedValue)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let model {
                    RootView().environment(model).environment(router)
                } else {
                    StartupFailureView(message: startupError ?? "Unknown error") {
                        do { model = AppModel(deps: try DependencyContainer.make()); startupError = nil }
                        catch { startupError = error.localizedDescription }
                    }
                }
            }
            .tint(.luminaPrimary)
        }
        .commands {
            CommandMenu("Go") {
                ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { i, s in
                    Button(s.title) { router.section = s }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
                Divider()
                Button("Search") { router.open(.search(""), in: .home) }.keyboardShortcut("f", modifiers: .command)
                Button("Find Duplicates") { router.open(.duplicates, in: .cleanup) }.keyboardShortcut("d", modifiers: [.command, .shift])
            }
            CommandMenu("Analysis") {
                Button("Scan Library") { model?.startAnalysis() }.keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
    }
}

struct StartupFailureView: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        EmptyStateView(symbol: "externaldrive.badge.exclamationmark", title: "Lumina couldn't open its database", message: "\(message)\n\nYour photos are safe. Free up some storage if the disk is full, then try again.", actionTitle: "Try again", action: retry)
    }
}
