import SwiftUI

struct PeopleView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var showHidden = false
    @State private var confirmOptIn = false
    @State private var confirmErase = false

    var body: some View {
        ScrollView {
            if !model.prefs.faceGroupingEnabled {
                EmptyStateView(symbol: "person.crop.square.badge.camera", title: "Face grouping is off", message: "This is optional. If you turn it on, Lumina detects faces on this device and stores the results here only.", actionTitle: "Turn on…") { confirmOptIn = true }
                    .padding(.top, 60)
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    Text("\(model.detectedFaceCount) face\(model.detectedFaceCount == 1 ? "" : "s") detected so far.").foregroundStyle(.secondary)
                    if !model.hasFaceModel {
                        Label("Grouping faces by person needs a face embedding model, and none is installed. Lumina can detect faces but won't guess who is who. You can install one in Settings → AI Intelligence.", systemImage: "info.circle")
                            .font(.callout).padding(14).luminaCard()
                    } else {
                        Button("Group new faces", systemImage: "person.2.badge.gearshape") { Task { await model.clusterFaces() } }.buttonStyle(.glassProminent)
                    }
                    let list = model.people.filter { showHidden || !$0.isHidden }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 18) {
                        ForEach(list) { p in
                            Button { router.open(.person(p.id)) } label: { FaceGroupCard(person: p) }.buttonStyle(.plain)
                        }
                    }
                    if model.people.contains(where: \.isHidden) { Toggle("Show hidden groups", isOn: $showHidden) }
                    Button("Delete all face data", role: .destructive) { confirmErase = true }
                }
                .padding(Theme.spacing)
            }
        }
        .navigationTitle("People")
        .confirmationDialog("Turn on face grouping?", isPresented: $confirmOptIn, titleVisibility: .visible) {
            Button("Turn on face analysis") { model.prefs.faceGroupingEnabled = true; model.prefs.scanningEnabled = true; model.startAnalysis() }
        } message: { Text("Face locations, and face embeddings if you install a model, are biometric data. They stay on this device, embeddings are encrypted, and you can delete them at any time.") }
        .confirmationDialog("Delete all face data?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Delete face data", role: .destructive) { Task { await model.deleteFaceData() } }
        } message: { Text("Removes detected faces, embeddings, groups and names from Lumina. Your photos aren't affected.") }
    }
}

struct PersonDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var name = ""
    @State private var selection: Set<UUID> = []

    var body: some View {
        if let person = model.people.first(where: { $0.id == id }) {
            List {
                Section("Name") {
                    TextField("Name", text: $name).onSubmit { rename() }
                    Button("Save name", action: rename).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || name == person.name)
                }
                Section("Matches") {
                    ForEach(person.faces) { f in
                        HStack {
                            PhotoThumbnail(id: f.photoID).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 10))
                                .onTapGesture { model.viewer = ViewerRequest(ids: person.faces.map(\.photoID), start: f.photoID) }
                            Text(model.byID[f.photoID]?.asset.creationDate.formatted(date: .abbreviated, time: .omitted) ?? "")
                            Spacer()
                            Button(selection.contains(f.id) ? "Deselect" : "Select", systemImage: selection.contains(f.id) ? "checkmark.circle.fill" : "circle") {
                                if selection.remove(f.id) == nil { selection.insert(f.id) }
                            }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                }
                Section("Fix this group") {
                    Button("Split selected into a new group") { let ids = Array(selection); selection = []; Task { await model.splitFaces(ids) } }
                        .disabled(selection.isEmpty || selection.count == person.faces.count)
                    Button("Remove selected matches", role: .destructive) { let ids = Array(selection); selection = []; Task { await model.removeFaces(ids) } }
                        .disabled(selection.isEmpty)
                    Menu("Merge into…") {
                        ForEach(model.people.filter { $0.id != id }) { other in
                            Button(other.name) { Task { await model.mergePerson(id, into: other.id); dismiss() } }
                        }
                    }
                    .disabled(model.people.count < 2)
                    Button(person.isHidden ? "Unhide group" : "Hide group") { Task { await model.setPerson(id, hidden: !person.isHidden) } }
                }
            }
            .navigationTitle(person.name)
            .onAppear { name = person.name }
        } else {
            EmptyStateView(symbol: "person.slash", title: "Group not found", message: "It may have been merged or deleted.")
        }
    }

    private func rename() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        Task { await model.renamePerson(id, to: n) }
    }
}
