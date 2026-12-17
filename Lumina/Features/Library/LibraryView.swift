import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var vm = LibraryViewModel()
    @AppStorage("gridColumns") private var columns = defaultColumns
    @AppStorage("defaultSort") private var defaultSort = LibraryViewModel.Sort.newest.rawValue
    @State private var confirmDelete = false
    @State private var share: ShareItems?
    @State private var namingAlbum = false
    @State private var albumName = ""

    static var defaultColumns: Int {
        #if os(macOS)
        0
        #else
        3
        #endif
    }

    var body: some View {
        @Bindable var vm = vm
        ScrollView {
            if !model.access.canRead {
                PermissionView().padding(.top, 80)
            } else if vm.sections.isEmpty {
                EmptyStateView(symbol: "photo.on.rectangle", title: "No items", message: model.photos.isEmpty ? "Your library is empty, or no photos have been shared with Lumina." : "Nothing matches these filters.")
                    .padding(.top, 80)
            } else {
                PhotoGrid(sections: vm.sections, columns: $columns, selecting: vm.selecting, selection: $vm.selection) { id in
                    model.viewer = ViewerRequest(ids: vm.visibleIDs, start: id)
                }
                Color.clear.frame(height: 1).onAppear { vm.loadMore(model.photos) }
            }
        }
        .navigationTitle("Library")
        .safeAreaInset(edge: .bottom) {
            if vm.selecting {
                PhotoSelectionToolbar(count: vm.selection.count, onShare: shareSelection, onAlbum: { namingAlbum = true }, onMemory: makeMemory) { confirmDelete = true }
            }
        }
        .toolbar {
            #if os(iOS)
            ToolbarItem { CameraButton() }
            #endif
            ToolbarItem {
                Menu("Filter and sort", systemImage: "line.3.horizontal.decrease") {
                    Picker("Group by", selection: $vm.grouping) { ForEach(LibraryViewModel.Grouping.allCases) { Text($0.rawValue).tag($0) } }
                    Picker("Sort", selection: $vm.sort) { ForEach(LibraryViewModel.Sort.allCases) { Text($0.rawValue).tag($0) } }
                    Picker("Media", selection: $vm.media) {
                        Text("All media").tag(MediaType?.none)
                        ForEach(MediaType.allCases) { Text($0.title).tag(MediaType?.some($0)) }
                    }
                    Toggle("Favorites only", isOn: $vm.favoritesOnly)
                    Toggle("RAW only", isOn: $vm.rawOnly)
                    Picker("Columns", selection: $columns) {
                        Text("Adaptive").tag(0)
                        ForEach(2...5, id: \.self) { Text("\($0) columns").tag($0) }
                    }
                }
                .accessibilityIdentifier("filterMenu")
            }
            ToolbarItem {
                Button(vm.selecting ? "Done" : "Select") {
                    vm.selecting.toggle()
                    if !vm.selecting { vm.selection = [] }
                }
                .accessibilityIdentifier("selectButton")
            }
        }
        .onAppear {
            vm.sort = LibraryViewModel.Sort(rawValue: defaultSort) ?? .newest
            consumeDeepLink(); vm.rebuild(model.photos)
        }
        .onChange(of: router.libraryFavoritesOnly) { consumeDeepLink() }
        .onChange(of: model.photos) { vm.rebuild(model.photos); vm.selection.formIntersection(model.byID.keys) }
        .onChange(of: [vm.grouping.rawValue, vm.sort.rawValue, vm.media?.rawValue ?? "", "\(vm.favoritesOnly)", "\(vm.rawOnly)"]) { vm.rebuild(model.photos) }
        .confirmationDialog("Delete \(vm.selection.count) item\(vm.selection.count == 1 ? "" : "s") ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let ids = Array(vm.selection)
                Task { if await model.delete(ids: ids) { vm.selection = []; vm.selecting = false } }
            }
        } message: {
            Text(model.deletionNote(for: vm.selection))
        }
        .alert("New album in Photos", isPresented: $namingAlbum) {
            TextField("Album name", text: $albumName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = albumName.trimmingCharacters(in: .whitespaces), ids = Array(vm.selection)
                guard !name.isEmpty else { return }
                Task {
                    do { try await model.deps.repository.createAlbum(title: name, ids: ids); vm.selection = []; vm.selecting = false; albumName = "" }
                    catch { model.report(error) }
                }
            }
        } message: {
            Text("This creates a real album in your system photo library.")
        }
        .sheet(item: $share) { ShareFilesSheet(items: $0) }
    }

    private func consumeDeepLink() {
        if router.libraryFavoritesOnly { vm.favoritesOnly = true; router.libraryFavoritesOnly = false }
    }

    private func shareSelection() {
        let ids = Array(vm.selection)
        Task {
            var urls: [URL] = []
            for id in ids {
                do { urls.append(try await model.deps.repository.exportFile(for: id, allowNetwork: true)) } catch { model.report(error) }
            }
            if !urls.isEmpty { share = ShareItems(urls: urls) }
        }
    }

    private func makeMemory() {
        let photos = vm.selection.compactMap { model.byID[$0] }
        Task {
            if let m = await model.createMemory(from: photos) {
                vm.selection = []; vm.selecting = false
                router.open(.memory(m.id))
            }
        }
    }
}
