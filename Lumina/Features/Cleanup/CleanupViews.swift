import SwiftUI

struct CleanupView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    var body: some View {
        List {
            if !model.access.canRead {
                PermissionView()
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.cleanup.totalReclaimable.byteString).font(.system(.largeTitle, design: .rounded, weight: .bold))
                        Text("in items you might want to review. An estimate: each item is counted once, and you decide what goes.").font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    Button { router.open(.storage) } label: { Label("Storage breakdown", systemImage: "chart.bar.fill") }
                }
                Section("Review") {
                    ForEach(CleanupCategory.allCases) { c in
                        let n = model.cleanup.candidates[c]?.count ?? 0
                        Button {
                            router.open(c == .exact || c == .similar ? .duplicates : .cleanupReview(c))
                        } label: {
                            HStack {
                                Label(c.title, systemImage: c.symbol)
                                Spacer()
                                let unscanned = !model.duplicatesScanned && [.exact, .similar, .bursts].contains(c)
                                Text(unscanned ? "Not scanned yet" : n == 0 ? "None" : "\(n)").foregroundStyle(.secondary).monospacedDigit()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("cleanup-\(c.rawValue)")
                    }
                }
            }
        }
        .navigationTitle("Clean Up")
    }
}

struct DuplicatesView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Set<String> = []
    @State private var reviewing = false

    var body: some View {
        List {
            if model.duplicateScanRunning {
                Section { HStack { ProgressView(); Text("Comparing photos…") } }
            } else if model.duplicates.isEmpty {
                EmptyStateView(symbol: "checkmark.circle", title: "No duplicates to review", message: model.photos.contains { $0.perceptualHash == nil } ? "Some photos haven't been analyzed yet, so look-alikes may be missing." : "Lumina didn't find any groups you haven't already dealt with.", actionTitle: "Scan again") {
                    Task { await model.scanDuplicates() }
                }
            }
            ForEach(DuplicateKind.allCases, id: \.self) { kind in
                let sets = model.duplicates.filter { $0.kind == kind }
                if !sets.isEmpty {
                    Section(kind.title) {
                        ForEach(sets) { set in
                            VStack(alignment: .leading, spacing: 10) {
                                DuplicateComparisonCard(set: set, selection: $selection)
                                Text("Keeping only the suggested photo could free about \(set.savings.byteString).").font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    Button("Keep Best") {
                                        for m in set.members { if m.id == set.recommendedID { selection.remove(m.id) } else { selection.insert(m.id) } }
                                    }
                                    .accessibilityIdentifier("keepBest")
                                    Menu("More") {
                                        Button("Select manually (clear selection)") { selection.subtract(set.members.map(\.id)) }
                                        Button("Ignore group") { resolve(set, "ignored") }
                                        Button("Mark as different") { resolve(set, "different") }
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
            }
        }
        .navigationTitle("Duplicates")
        .toolbar {
            Button("Rescan", systemImage: "arrow.clockwise") { Task { await model.scanDuplicates() } }.disabled(model.duplicateScanRunning)
        }
        .safeAreaInset(edge: .bottom) {
            if !selection.isEmpty {
                FloatingActionBar {
                    Text("\(selection.count) selected").font(.subheadline.weight(.semibold))
                    Button("Review Selected") { reviewing = true }.accessibilityIdentifier("reviewSelected")
                }
            }
        }
        .task { if model.duplicates.isEmpty { await model.scanDuplicates() } }
        .sheet(isPresented: $reviewing) { DeletionReviewSheet(ids: $selection) }
    }

    private func resolve(_ set: DuplicateSet, _ status: String) {
        selection.subtract(set.members.map(\.id))
        Task { await model.resolve(set, status: status) }
    }
}

struct CleanupReviewView: View {
    @Environment(AppModel.self) private var model
    let category: CleanupCategory
    @State private var selection: Set<String> = []
    @State private var reviewing = false
    @AppStorage("gridColumns") private var columns = 3
    var body: some View {
        let photos = (model.cleanup.candidates[category] ?? []).compactMap { model.byID[$0] }
        ScrollView {
            if photos.isEmpty {
                EmptyStateView(symbol: "checkmark.circle", title: "Nothing to review", message: category == .bursts ? "Burst groups appear after a duplicate scan." : "Lumina has no suggestions in this category right now.", actionTitle: category == .bursts ? "Scan now" : nil) {
                    Task { await model.scanDuplicates() }
                }
                .padding(.top, 80)
            } else {
                Text("Nothing is selected for you. Tap the items you want to remove.").font(.footnote).foregroundStyle(.secondary).padding()
                PhotoGrid(sections: [PhotoSection(id: category.id, title: nil, photos: photos)], columns: $columns, selecting: true, selection: $selection) { _ in }
            }
        }
        .navigationTitle(category.title)
        .toolbar {
            if !photos.isEmpty {
                Button(selection.count == photos.count ? "Deselect all" : "Select all") {
                    selection = selection.count == photos.count ? [] : Set(photos.map(\.id))
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !selection.isEmpty {
                FloatingActionBar {
                    Text("\(selection.count) selected").font(.subheadline.weight(.semibold))
                    Button("Review Selected") { reviewing = true }
                }
            }
        }
        .sheet(isPresented: $reviewing) { DeletionReviewSheet(ids: $selection) }
    }
}

/// The last stop before PhotoKit: shows exactly what will go and asks for confirmation.
struct DeletionReviewSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var ids: Set<String>
    @State private var confirm = false
    var body: some View {
        let photos = ids.compactMap { model.byID[$0] }.sorted { $0.asset.creationDate > $1.asset.creationDate }
        NavigationStack {
            List {
                Section {
                    LabeledContent("Items", value: "\(photos.count)")
                    LabeledContent("Estimated space", value: photos.reduce(Int64(0)) { $0 + $1.bytes }.byteString)
                } footer: {
                    Text("Sizes describe the original files. Space freed on this device can differ, especially with iCloud Photos, and deleted items may stay in Recently Deleted for up to 30 days. If you use iCloud Photos, they're removed from your other devices too.")
                }
                Section("Will be deleted") {
                    ForEach(photos) { p in
                        HStack {
                            PhotoThumbnail(id: p.id, maxPixel: 200).frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading) {
                                Text(p.asset.creationDate.formatted(date: .abbreviated, time: .shortened)).font(.subheadline)
                                Text(p.bytes.byteString).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Keep") { ids.remove(p.id) }.buttonStyle(.bordered)
                        }
                    }
                }
            }
            .navigationTitle("Review")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Delete Selected", role: .destructive) { confirm = true }.disabled(photos.isEmpty).accessibilityIdentifier("deleteSelected")
                }
            }
            .confirmationDialog("Delete \(photos.count) item\(photos.count == 1 ? "" : "s") ?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    let targets = photos.map(\.id)
                    Task {
                        if await model.delete(ids: targets) {
                            ids.subtract(targets); dismiss()
                            await model.scanDuplicates()
                        }
                    }
                }
            } message: {
                Text(model.deletionNote(for: photos.map(\.id)))
            }
        }
        #if os(macOS)
        .frame(width: 500, height: 540)
        #endif
    }
}
