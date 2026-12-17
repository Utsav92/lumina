import SwiftUI
import UniformTypeIdentifiers
import AVKit

struct MemoriesView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var suggestions: [[IndexedPhoto]] = []
    @State private var creating = false

    var body: some View {
        List {
            if !model.memories.isEmpty {
                Section("Your memories") {
                    ForEach(model.memories) { m in
                        Button { router.open(.memory(m.id)) } label: {
                            row(cover: m.assetIDs.first, title: m.title, subtitle: m.summary)
                        }
                        .buttonStyle(.plain)
                        .swipeActions { Button("Delete", role: .destructive) { Task { await model.deleteMemory(m.id) } } }
                        .contextMenu { Button("Delete memory", role: .destructive) { Task { await model.deleteMemory(m.id) } } }
                    }
                }
            }
            Section("Quick ideas") {
                idea("Your year in photos", .dateBetween(Calendar.current.date(from: Calendar.current.dateComponents([.year], from: .now)) ?? .now, .now))
                idea("Last month's adventures", .withinDays(31))
                idea("One year ago today", .onThisDay)
                idea("Moments with your pets", .any([.category(.dogs), .category(.cats)]))
            }
            Section("Events found in your library") {
                if suggestions.isEmpty { Text("Events appear when there are a few photos taken close together.").foregroundStyle(.secondary) }
                ForEach(Array(suggestions.prefix(12).enumerated()), id: \.offset) { _, e in
                    let t = MemoryBuilder.template(e)
                    Button { create(e) } label: { row(cover: e.first?.id, title: t.title, subtitle: t.summary) }.buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Memories")
        .disabled(creating)
        .overlay { if creating { ProgressView("Creating memory…").padding(24).luminaCard() } }
        .task(id: model.photos.count) {
            let input = model.photos
            suggestions = await Task.detached { MemoryBuilder.suggestions(from: input) }.value
        }
    }

    private func row(cover: String?, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            if let cover, model.byID[cover] != nil {
                PhotoThumbnail(id: cover, maxPixel: 240).frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func idea(_ title: String, _ rule: AlbumRule) -> some View {
        let photos = model.photos(matching: rule)
        return Button { create(photos) } label: { LabeledContent(title, value: photos.isEmpty ? "No photos yet" : "\(photos.count)") }
            .disabled(photos.isEmpty)
    }

    private func create(_ photos: [IndexedPhoto]) {
        creating = true
        Task {
            let m = await model.createMemory(from: photos)
            creating = false
            if let m { router.open(.memory(m.id)) }
        }
    }
}

struct MemoryPlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: UUID
    @State private var index = 0
    @State private var playing = true
    @State private var exportProgress: Double?
    @State private var exportTask: Task<Void, Never>?
    @State private var share: ShareItems?
    @State private var music: URL?
    @State private var pickingMusic = false

    var body: some View {
        if let m = model.memories.first(where: { $0.id == id }) {
            let ids = m.assetIDs.filter { model.byID[$0] != nil }
            VStack(spacing: 16) {
                ZStack {
                    Color.black
                    if ids.isEmpty {
                        Text("The photos in this memory are no longer in your library.").foregroundStyle(.white)
                    } else {
                        let current = ids[index % ids.count]
                        if model.byID[current]?.asset.mediaType == .video {
                            MemoryClipView(id: current, playing: playing).id(current).transition(.opacity)
                        } else {
                            PhotoThumbnail(id: current, maxPixel: 1400).id(current).transition(.opacity)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                VStack(spacing: 4) {
                    Text(m.title).font(.luminaSection).multilineTextAlignment(.center)
                    Text(m.summary).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if let p = exportProgress {
                    ProgressView(value: p) { Text("Rendering video…") }
                    Button("Cancel export") { exportTask?.cancel() }
                } else {
                    HStack {
                        Button(playing ? "Pause" : "Play", systemImage: playing ? "pause.fill" : "play.fill") { playing.toggle() }
                        Button(music?.lastPathComponent ?? "Add music", systemImage: "music.note") { pickingMusic = true }
                        Button("Export video", systemImage: "square.and.arrow.up") { export(ids) }.disabled(ids.isEmpty)
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding()
            .navigationTitle("Memory")
            .task(id: playing) {
                guard playing else { return }
                while !Task.isCancelled {
                    let asset = ids.isEmpty ? nil : model.byID[ids[index % ids.count]]?.asset
                    let seconds = asset?.mediaType == .video ? max(1.5, min(asset?.duration ?? 0, ExportService.maxClipSeconds)) : 2.8
                    do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { index += 1 }
                }
            }
            .fileImporter(isPresented: $pickingMusic, allowedContentTypes: [.audio]) { result in
                switch result {
                case .success(let url): music = url
                case .failure(let e): model.report(e)
                }
            }
            .sheet(item: $share) { ShareFilesSheet(items: $0) }
            .onDisappear { exportTask?.cancel() }
        } else {
            EmptyStateView(symbol: "play.slash", title: "Memory not found", message: "It may have been deleted.")
        }
    }

    private func export(_ ids: [String]) {
        exportProgress = 0
        let repo = model.deps.repository, track = music
        exportTask = Task {
            do {
                let url = try await ExportService.renderMemory(ids: ids, repository: repo, music: track, allowNetwork: true) { p in
                    await MainActor.run { exportProgress = p }
                }
                share = ShareItems(urls: [url])
            } catch { model.report(error) }
            exportProgress = nil
        }
    }
}

/// Muted, control-free playback of one video inside a memory.
private struct MemoryClipView: View {
    @Environment(AppModel.self) private var model
    let id: String
    let playing: Bool
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            PhotoThumbnail(id: id, maxPixel: 1400)
            if let player { VideoPlayer(player: player).allowsHitTesting(false) }
        }
        .task {
            guard let item = try? await model.deps.repository.videoItem(for: id, allowNetwork: true).value else { return }
            let p = AVPlayer(playerItem: item)
            p.isMuted = true
            player = p
            if playing { p.play() }
        }
        .onChange(of: playing) { if playing { player?.play() } else { player?.pause() } }
        .onDisappear { player?.pause() }
    }
}
