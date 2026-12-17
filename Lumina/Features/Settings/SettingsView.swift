import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("gridColumns") private var columns = 3
    @AppStorage("defaultSort") private var defaultSort = LibraryViewModel.Sort.newest.rawValue
    @AppStorage("classificationEnabled") private var classification = true
    @AppStorage("qualityEnabled") private var quality = true
    @AppStorage("semanticEnabled") private var semantic = true
    @AppStorage("allowICloudDownloads") private var downloads = false
    @AppStorage("chargingOnly") private var chargingOnly = true
    @AppStorage("wifiOnlyDownloads") private var wifiOnly = true
    @AppStorage("appLock") private var appLock = false
    @State private var confirm: Destructive?
    @AppStorage("speechSearchEnabled") private var speech = false
    @State private var importing: ModelManager.Kind?
    @State private var lockError: String?
    @State private var dbSize: Int64 = 0
    @State private var modelSize: Int64 = 0

    enum Destructive: String, Identifiable {
        case faces = "Delete face data", ocr = "Delete recognized text", ai = "Delete all AI metadata", reset = "Reset Lumina"
        var id: String { rawValue }
        var message: String {
            switch self {
            case .faces: "Removes detected faces, embeddings, groups and names, and turns face grouping off."
            case .ocr: "Removes all recognized text and turns text recognition off."
            case .ai: "Removes categories, quality scores, hashes, text, faces and embeddings, and pauses scanning."
            case .reset: "Removes all analysis, smart albums, memories and preferences. Your photos are not touched."
            }
        }
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section("General") {
                Picker("Appearance", selection: $model.prefs.appearance) {
                    Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark")
                }
                Picker("Grid density", selection: $columns) {
                    Text("Adaptive").tag(0)
                    ForEach(2...5, id: \.self) { Text("\($0) columns").tag($0) }
                }
                Picker("Default sorting", selection: $defaultSort) {
                    ForEach(LibraryViewModel.Sort.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                #if os(iOS)
                Button("Language (opens System Settings)") { SystemSettings.openPhotoPermissions() }
                #else
                LabeledContent("Language", value: "Follows System Settings")
                #endif
            }
            Section {
                Toggle("Automatic classification", isOn: $classification)
                Toggle("Quality analysis", isOn: $quality)
                Toggle("Text recognition (OCR)", isOn: $model.prefs.ocrEnabled)
                Toggle("Search spoken words in videos", isOn: $speech).disabled(!model.prefs.ocrEnabled)
                    .onChange(of: speech) { if speech { model.startAnalysis() } }
                Toggle("Face grouping", isOn: $model.prefs.faceGroupingEnabled)
                Toggle("Semantic search", isOn: $semantic).disabled(!model.hasCLIP)
                VStack(alignment: .leading) {
                    LabeledContent("Confidence threshold", value: model.prefs.confidenceThreshold.formatted(.percent.precision(.fractionLength(0))))
                    Slider(value: $model.prefs.confidenceThreshold, in: 0.1...0.9, step: 0.05) { Text("Confidence threshold") }
                }
                Button("Rebuild search index") { Task { await model.rebuildSearchIndex() } }.disabled(!model.hasCLIP)
            } header: { Text("AI Intelligence") } footer: {
                Text(model.hasCLIP ? "Semantic search is using your installed CLIP model." : "Semantic search needs a CLIP model. Keyword, category, date and text search work without it.")
            }
            Section {
                modelRow(.clip, "Image-text search (CLIP)", installed: model.hasCLIP, hint: "Folder with two encoders and tokenizer files")
                modelRow(.face, "Face embeddings", installed: model.hasFaceModel, hint: ".mlpackage, 112×112 input")
                modelRow(.classifier, "Custom classifier", installed: model.hasCustomClassifier, hint: "Optional. Vision's classifier is used otherwise")
            } header: { Text("Model information") } footer: {
                Text("Models are optional, are installed from files you choose, and run on this device.")
            }
            Section("Scanning") {
                Toggle("Background scanning", isOn: $model.prefs.backgroundProcessingEnabled)
                Toggle("Only while charging", isOn: $chargingOnly).disabled(!model.prefs.backgroundProcessingEnabled)
                Toggle("Download iCloud originals for analysis", isOn: $downloads)
                Toggle("Wi-Fi only for those downloads", isOn: $wifiOnly).disabled(!downloads)
                if model.isAnalyzing {
                    Button(model.progress.state == .paused ? "Resume analysis" : "Pause analysis") { model.togglePause() }
                    LabeledContent("Scan progress", value: "\(model.progress.analyzed) of \(model.progress.total)")
                } else {
                    Button("Rescan library") { model.prefs.scanningEnabled = true; model.startAnalysis() }
                }
            }
            Section {
                Toggle("App lock", isOn: Binding(get: { appLock }, set: { on in
                    Task {
                        let r = await BiometricLock.authenticate(reason: on ? "Turn on App Lock" : "Turn off App Lock")
                        if r.ok { appLock = on; WidgetPublisher.publish(model) } else { lockError = r.message }
                    }
                }))
                if let lockError { Text(lockError).font(.caption).foregroundStyle(Color.luminaDestructive) }
                Button("Photo permissions") { SystemSettings.openPhotoPermissions() }
                #if os(iOS)
                if model.access == .limited { Button("Update selected photos") { SystemSettings.presentLimitedPicker() } }
                #endif
                Button("Clear search history") { model.defaults.removeObject(forKey: "searchHistory") }
                Button(Destructive.faces.rawValue, role: .destructive) { confirm = .faces }
                Button(Destructive.ocr.rawValue, role: .destructive) { confirm = .ocr }
                Button(Destructive.ai.rawValue, role: .destructive) { confirm = .ai }
                Button(Destructive.reset.rawValue, role: .destructive) { confirm = .reset }
            } header: { Text("Privacy") } footer: {
                Text("Analysis results are stored in Lumina's private container on this device. Recognized text and face embeddings are encrypted with a key in your Keychain. Nothing is uploaded.")
            }
            if SyncService.containerID != nil {
            Section {
                    Toggle("Sync albums and preferences with iCloud", isOn: $model.prefs.cloudSyncEnabled)
                    if model.prefs.cloudSyncEnabled { Button("Sync now") { Task { await model.syncNow() } } }
            } header: { Text("Sync") } footer: {
                Text("Only portable smart album rules and a few preferences. Never photos, people, faces or recognized text.")
            }
            }
            Section("Storage") {
                LabeledContent("Thumbnail cache", value: "In memory, up to 160 MB")
                LabeledContent("Analysis database", value: model.deps.config.isDemo ? "In memory (demo)" : dbSize.byteString)
                LabeledContent("Model storage", value: modelSize.byteString)
                Button("Clear cache") { model.clearCache() }
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                NavigationLink("Privacy policy") { TextPage(title: "Privacy", text: AboutText.privacy) }
                NavigationLink("Open-source licenses") { TextPage(title: "Open-source licenses", text: AboutText.openSource) }
                NavigationLink("Model licenses") { TextPage(title: "Model licenses", text: AboutText.models) }
                NavigationLink("Help and support") { TextPage(title: "Help", text: AboutText.help) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .task {
            let root = model.deps.config.rootDirectory, dir = root.appending(path: "Models")
            (dbSize, modelSize) = await Task.detached { (StorageService.databaseBytes(root: root), StorageService.size(of: dir)) }.value
        }
        .confirmationDialog(confirm?.rawValue ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible, presenting: confirm) { action in
            Button(action.rawValue, role: .destructive) {
                Task {
                    switch action {
                    case .faces: await model.deleteFaceData()
                    case .ocr: await model.deleteOCRData()
                    case .ai: await model.deleteAllAnalysis()
                    case .reset: await model.resetApp()
                    }
                }
            }
        } message: { Text($0.message) }
        .fileImporter(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }),
                      allowedContentTypes: importing == .clip ? [.folder] : [.item, .package, .folder]) { [kind = importing] result in
            guard let kind else { return }
            switch result {
            case .success(let url): Task { await model.installModel(kind, from: url) }
            case .failure(let e): model.report(e)
            }
        }
    }

    private func modelRow(_ kind: ModelManager.Kind, _ title: String, installed: Bool, hint: String) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title)
                Text(installed ? "Installed" : hint).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if installed {
                Button("Remove", role: .destructive) { Task { await model.removeModel(kind) } }.buttonStyle(.borderless)
            } else {
                Button("Install…") { importing = kind }.buttonStyle(.borderless)
            }
        }
    }
}

struct TextPage: View {
    let title: String
    let text: String
    var body: some View {
        ScrollView { Text(text).textSelection(.enabled).frame(maxWidth: 640, alignment: .leading).padding() }
            .navigationTitle(title)
    }
}

enum AboutText {
    static let privacy = """
    Lumina analyzes your photos on this device. It has no accounts, no analytics, no advertising and no third-party SDKs.

    What is stored: references to photos, categories, quality scores, image hashes and feature vectors. If enabled: recognized text (encrypted) and face data (embeddings encrypted).

    Where: in Lumina's private app container. Widget previews, if you use widgets, are kept in Lumina's App Group and hidden while App Lock is on.

    Network: Apple services only. If a photo is stored only in iCloud, viewing, sharing or exporting it downloads it from your iCloud Photos. Downloading originals for background analysis and looking up place names from photo coordinates are both off until you turn them on. MapKit loads map tiles when you open a map.
    """
    static let openSource = "Lumina has no third-party code dependencies. It is built on Apple system frameworks."
    static let models = """
    Built in: Apple Vision classifiers, text recognition, feature prints and aesthetics scoring, provided by the operating system. Apple Foundation Models are used when available.

    Optional, installed by you: OpenAI CLIP ViT-B/32 (MIT License) for image-text search. Any other model you install is subject to its own license.
    """
    static let help = """
    Photos aren't appearing: check Settings → Privacy → Photo permissions. With limited access, Lumina only sees the photos you selected.

    Analysis seems stuck: it pauses when the device is very hot or under memory pressure, and skips items that are only in iCloud unless downloads are on.

    Search misses something: make sure the photo has been analyzed, and try a category or a word that appears in it. Visual search by description needs a CLIP model.
    """
}
