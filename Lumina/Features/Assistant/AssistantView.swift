import SwiftUI
import Observation

@MainActor @Observable
final class AssistantViewModel {
    struct Message: Identifiable {
        let id = UUID()
        var fromUser: Bool
        var text: String
        var pending: AssistantAction?
    }
    var messages: [Message] = []
    var draft = ""
    var thinking = false
    private let engine = AssistantEngine()

    func send(_ model: AppModel, _ router: AppRouter) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !thinking else { return }
        draft = ""
        messages.append(Message(fromUser: true, text: text))
        thinking = true
        let dupes = "There are \(model.duplicates.count) duplicate groups awaiting review.\(model.duplicates.isEmpty ? " Open the screen to run a scan." : "")"
        let storage = "\(model.photos.count) items, about \(model.photos.reduce(Int64(0)) { $0 + $1.bytes }.byteString). About \(model.cleanup.totalReclaimable.byteString) may be worth reviewing."
        Task {
            let reply = await engine.respond(to: text, duplicateSummary: dupes, storageSummary: storage)
            thinking = false
            messages.append(Message(fromUser: false, text: reply.text))
            for a in reply.actions {
                if a.needsConfirmation { messages.append(Message(fromUser: false, text: label(a), pending: a)) }
                else { perform(a, router) }
            }
        }
    }

    private func label(_ a: AssistantAction) -> String {
        switch a {
        case .proposeSmartAlbum(let t, let q): "Create smart album “\(t)” from: \(q)"
        case .proposeMemory(let q): "Create a memory from: \(q)"
        default: ""
        }
    }

    func perform(_ a: AssistantAction, _ router: AppRouter) {
        switch a {
        case .showSearch(let q): router.open(.search(q))
        case .showDuplicates: router.open(.duplicates)
        case .showLowQuality: router.open(.cleanupReview(.blurry))
        case .showStorage: router.open(.storage)
        case .showLargestVideos: router.open(.largestVideos)
        case .proposeSmartAlbum, .proposeMemory: break
        }
    }

    func confirm(_ message: Message, _ model: AppModel, _ router: AppRouter) {
        guard let action = message.pending, let i = messages.firstIndex(where: { $0.id == message.id }) else { return }
        messages[i].pending = nil
        Task {
            switch action {
            case .proposeSmartAlbum(let title, let query):
                guard let rule = CommandParser.rule(for: query) else {
                    messages.append(Message(fromUser: false, text: "I couldn't turn that into album rules. Try naming a category, date or place.")); return
                }
                let info = SmartAlbumInfo(id: UUID(), title: title, rule: rule)
                await model.save(album: info)
                router.open(.smartAlbum(info.id))
            case .proposeMemory(let query):
                var q = QueryParser().parse(query)
                q.terms.removeAll { ["trip", "to", "memory"].contains($0) }
                if let m = await model.createMemory(from: await model.search(q)) { router.open(.memory(m.id)) }
            default: break
            }
        }
    }

    func dismiss(_ message: Message) {
        messages.removeAll { $0.id == message.id }
    }
}

struct AssistantView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var vm = AssistantViewModel()
    var body: some View {
        @Bindable var vm = vm
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let status = AssistantEngine.modelStatus {
                            Label("\(status) Lumina AI is using its built-in command parser.", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                        }
                        if vm.messages.isEmpty {
                            ForEach(["Find all my beach photos", "How many duplicate photos do I have?", "Show me receipts from the last three months", "Create an album of my best nature pictures"], id: \.self) { s in
                                FilterChip(title: s, isOn: false) { vm.draft = s; vm.send(model, router) }
                            }
                        }
                        ForEach(vm.messages) { m in bubble(m).id(m.id) }
                        if vm.thinking { ProgressView() }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: vm.messages.count) { if let last = vm.messages.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            HStack {
                TextField("Ask about your photos", text: $vm.draft).textFieldStyle(.plain).onSubmit { vm.send(model, router) }
                    .padding(.horizontal, 16).padding(.vertical, 12).luminaGlass()
                Button("Send", systemImage: "arrow.up") { vm.send(model, router) }
                    .labelStyle(.iconOnly).buttonStyle(.glassProminent).buttonBorderShape(.circle).controlSize(.large)
                    .disabled(vm.draft.isEmpty || vm.thinking)
            }
            .padding()
        }
        .navigationTitle("Lumina AI")
    }

    @ViewBuilder private func bubble(_ m: AssistantViewModel.Message) -> some View {
        if m.pending != nil {
            VStack(alignment: .leading, spacing: 10) {
                Text(m.text).font(.subheadline.weight(.medium))
                HStack {
                    Button("Confirm") { vm.confirm(m, model, router) }.buttonStyle(.glassProminent)
                    Button("Not now") { vm.dismiss(m) }.buttonStyle(.glass)
                }
            }
            .padding(14).luminaCard()
        } else {
            Text(m.text)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundStyle(m.fromUser ? .white : .primary)
                .background(m.fromUser ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(.quaternary), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .frame(maxWidth: .infinity, alignment: m.fromUser ? .trailing : .leading)
        }
    }
}
