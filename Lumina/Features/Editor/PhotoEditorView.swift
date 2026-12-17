#if os(iOS)
import SwiftUI
import CoreImage

struct PhotoEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let photoID: String
    let onSaved: () -> Void

    enum Tool: String, CaseIterable, Identifiable {
        case adjust = "Adjust", filters = "Filters", effects = "Effects", crop = "Crop", magic = "Magic", draw = "Draw", text = "Text"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .adjust: "slider.horizontal.3"
            case .filters: "camera.filters"
            case .effects: "sparkles"
            case .crop: "crop.rotate"
            case .magic: "wand.and.stars"
            case .draw: "pencil.tip"
            case .text: "textformat"
            }
        }
    }

    @State private var full: CGImage?
    @State private var small: CGImage?
    @State private var preview: CGImage?
    @State private var edit = PhotoEdit()
    @State private var history: [PhotoEdit] = []
    @State private var tool = Tool.adjust
    @State private var effectGroup = PhotoEffect.Group.glitch
    @State private var activeEffect: PhotoEffect?
    @State private var adjustment = PhotoEdit.Adjustment.exposure
    @State private var mask: CGImage?
    @State private var faces: [CGRect]?
    @State private var working = false
    @State private var message: String?
    @State private var comparing = false
    @State private var ink = PhotoEdit.Ink.palette[2]
    @State private var brush = 0.012
    @State private var liveStroke: PhotoEdit.Stroke?
    @State private var newText = ""
    @State private var textSize = 0.08
    @State private var cropStart: CGRect?
    @State private var share: ShareItems?
    @State private var confirmDiscard = false

    private struct RenderKey: Equatable { var edit: PhotoEdit; var cropping: Bool; var hasMask: Bool; var faces: Int; var comparing: Bool; var loaded: Bool }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                canvas
                if let message { Text(message).font(.footnote).foregroundStyle(.orange).padding(.horizontal).padding(.top, 6) }
                panel.frame(height: 178)
                Picker("Tool", selection: $tool) {
                    ForEach(Tool.allCases) { t in Image(systemName: t.symbol).accessibilityLabel(t.rawValue).tag(t) }
                }
                .pickerStyle(.segmented).padding([.horizontal, .bottom])
            }
            .background(.black)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(tool.rawValue)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if edit == PhotoEdit() { dismiss() } else { confirmDiscard = true } }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Undo", systemImage: "arrow.uturn.backward") { if let last = history.popLast() { edit = last } }.disabled(history.isEmpty)
                    Button("Share", systemImage: "square.and.arrow.up") { Task { await shareEdited() } }.disabled(full == nil || working)
                    Button("Save") { Task { await save() } }.disabled(full == nil || working || (edit == PhotoEdit() && newText.trimmingCharacters(in: .whitespaces).isEmpty)).accessibilityIdentifier("editorSave")
                }
            }
            .confirmationDialog("Discard your edits?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
            }
            .sheet(item: $share) { ShareFilesSheet(items: $0) }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .task { await load() }
        .task(id: RenderKey(edit: edit, cropping: tool == .crop, hasMask: mask != nil, faces: faces?.count ?? -1, comparing: comparing, loaded: small != nil)) { await renderPreview() }
    }

    private func change(_ body: (inout PhotoEdit) -> Void) {
        history.append(edit); body(&edit)
    }

    private var canvas: some View {
        GeometryReader { geo in
            ZStack {
                if let preview {
                    let s = min((geo.size.width - 24) / CGFloat(preview.width), (geo.size.height - 24) / CGFloat(preview.height))
                    let size = CGSize(width: CGFloat(preview.width) * s, height: CGFloat(preview.height) * s)
                    Image(decorative: preview, scale: 1).resizable()
                        .frame(width: size.width, height: size.height)
                        .overlay { overlay(size) }
                        .coordinateSpace(.named("photo"))
                } else { ProgressView() }
                if working { ProgressView().controlSize(.large).padding(20).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16)) }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    @ViewBuilder private func overlay(_ size: CGSize) -> some View {
        switch tool {
        case .crop: cropOverlay(size)
        case .draw:
            ZStack {
                Color.clear.contentShape(Rectangle())
                if let s = liveStroke {
                    Path { p in p.addLines(s.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }) }
                        .stroke(Color(cgColor: s.ink.cg), style: StrokeStyle(lineWidth: s.width * size.width, lineCap: .round, lineJoin: .round))
                }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let p = CGPoint(x: min(1, max(0, v.location.x / size.width)), y: min(1, max(0, v.location.y / size.height)))
                    if liveStroke == nil { liveStroke = PhotoEdit.Stroke(points: [p], ink: ink, width: brush) } else { liveStroke?.points.append(p) }
                }
                .onEnded { _ in if let s = liveStroke { change { $0.strokes.append(s) } }; liveStroke = nil })
        case .text:
            ZStack {
                ForEach(edit.labels) { l in
                    Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1.5).background(Circle().fill(.black.opacity(0.25)))
                        .frame(width: 26, height: 26)
                        .overlay(Image(systemName: "arrow.up.and.down.and.arrow.left.and.right").font(.system(size: 11)))
                        .position(x: l.position.x * size.width, y: min(size.height - 14, l.position.y * size.height + l.size * size.width * 0.8))
                        .gesture(DragGesture(coordinateSpace: .named("photo")).onEnded { v in
                            change { e in
                                guard let i = e.labels.firstIndex(where: { $0.id == l.id }) else { return }
                                e.labels[i].position.x = min(1, max(0, e.labels[i].position.x + v.translation.width / size.width))
                                e.labels[i].position.y = min(1, max(0, e.labels[i].position.y + v.translation.height / size.height))
                            }
                        })
                }
            }
        default: EmptyView()
        }
    }

    private func cropOverlay(_ size: CGSize) -> some View {
        let c = edit.crop
        let r = CGRect(x: c.minX * size.width, y: c.minY * size.height, width: c.width * size.width, height: c.height * size.height)
        return ZStack {
            Path { p in p.addRect(CGRect(origin: .zero, size: size)); p.addRect(r) }
                .fill(.black.opacity(0.55), style: FillStyle(eoFill: true)).allowsHitTesting(false)
            Rectangle().strokeBorder(.white, lineWidth: 1.5).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY).allowsHitTesting(false)
            ForEach(0..<4, id: \.self) { i in
                let left = i % 2 == 0, top = i < 2
                Circle().fill(.white).frame(width: 24, height: 24).frame(width: 48, height: 48).contentShape(Rectangle())
                    .position(x: left ? r.minX : r.maxX, y: top ? r.minY : r.maxY)
                    .gesture(DragGesture(coordinateSpace: .named("photo"))
                        .onChanged { v in
                            if cropStart == nil { cropStart = edit.crop; history.append(edit) }
                            guard let s = cropStart else { return }
                            let dx = v.translation.width / size.width, dy = v.translation.height / size.height
                            var x0 = s.minX, x1 = s.maxX, y0 = s.minY, y1 = s.maxY
                            if left { x0 = min(x1 - 0.1, max(0, x0 + dx)) } else { x1 = max(x0 + 0.1, min(1, x1 + dx)) }
                            if top { y0 = min(y1 - 0.1, max(0, y0 + dy)) } else { y1 = max(y0 + 0.1, min(1, y1 + dy)) }
                            edit.crop = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                        }
                        .onEnded { _ in cropStart = nil })
            }
        }
    }

    @ViewBuilder private var panel: some View {
        switch tool {
        case .adjust:
            VStack(spacing: 12) {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(PhotoEdit.Adjustment.allCases) { a in
                            Button(a.rawValue) { adjustment = a }
                                .buttonStyle(.bordered).tint(a == adjustment ? Color.accentColor : (edit.values[a] ?? 0) != 0 ? .orange : .gray)
                        }
                    }
                    .padding(.horizontal)
                }
                .scrollIndicators(.hidden)
                Slider(value: Binding(get: { edit.values[adjustment] ?? 0 }, set: { edit.values[adjustment] = $0 }), in: adjustment.range) {
                    Text(adjustment.rawValue)
                } onEditingChanged: { if $0 { history.append(edit) } }
                .padding(.horizontal, 24).accessibilityIdentifier("adjustSlider")
                HStack {
                    Button("Reset \(adjustment.rawValue.lowercased())") { change { $0.values[adjustment] = nil } }.disabled(edit.values[adjustment] == nil)
                    Spacer()
                    Text("Hold to compare").foregroundStyle(comparing ? .primary : .secondary)
                        .padding(.vertical, 8)
                        .onLongPressGesture(minimumDuration: 60, perform: {}, onPressingChanged: { comparing = $0 })
                }
                .font(.footnote).padding(.horizontal, 24)
            }
        case .filters:
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(PhotoEdit.Look.allCases) { l in
                        Button { change { $0.look = l } } label: {
                            VStack(spacing: 6) {
                                LookThumb(source: small, look: l)
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(edit.look == l ? Color.accentColor : .clear, lineWidth: 3))
                                Text(l.rawValue).font(.caption2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
        case .effects: effectsPanel
        case .crop:
            VStack(spacing: 14) {
                HStack {
                    Button("Rotate", systemImage: "rotate.right") { change { $0.quarterTurns += 1; $0.crop = CGRect(x: 0, y: 0, width: 1, height: 1) } }
                    Button("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") { change { $0.flipped.toggle() } }
                    Button("Reset", systemImage: "arrow.counterclockwise") { change { $0.crop = CGRect(x: 0, y: 0, width: 1, height: 1); $0.straighten = 0; $0.quarterTurns = 0; $0.flipped = false } }
                }
                .buttonStyle(.bordered).font(.footnote)
                ScrollView(.horizontal) {
                    HStack {
                        ForEach([("Square", 1.0), ("4:5", 0.8), ("3:4", 0.75), ("4:3", 4.0 / 3), ("16:9", 16.0 / 9), ("9:16", 9.0 / 16)], id: \.0) { name, ratio in
                            Button(name) { setAspect(ratio) }.buttonStyle(.bordered).font(.footnote)
                        }
                    }
                    .padding(.horizontal)
                }
                .scrollIndicators(.hidden)
                HStack {
                    Text("Straighten").font(.footnote)
                    Slider(value: $edit.straighten, in: -30...30) { Text("Straighten") } onEditingChanged: { if $0 { history.append(edit) } }
                    Text("\(Int(edit.straighten))°").font(.footnote.monospacedDigit()).frame(width: 38)
                }
                .padding(.horizontal, 24)
            }
        case .magic:
            VStack(spacing: 16) {
                Toggle(isOn: Binding(get: { edit.autoEnhance }, set: { on in change { $0.autoEnhance = on } })) { Label("Auto enhance", systemImage: "wand.and.sparkles") }
                Toggle(isOn: Binding(get: { edit.hideFaces }, set: { on in Task { await setHideFaces(on) } })) { Label("Hide faces", systemImage: "person.crop.square.badge.camera") }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Background").font(.footnote).foregroundStyle(.secondary)
                    Picker("Background", selection: Binding(get: { edit.background }, set: { b in Task { await setBackground(b) } })) {
                        ForEach(PhotoEdit.Background.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).disabled(working)
                }
            }
            .padding(.horizontal, 24)
        case .draw:
            VStack(spacing: 18) {
                swatches
                HStack {
                    Image(systemName: "scribble").font(.caption)
                    Slider(value: $brush, in: 0.004...0.05) { Text("Brush size") }
                    Image(systemName: "scribble").font(.title2)
                }
                Text("Draw on the photo with your finger").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
        case .text:
            VStack(spacing: 14) {
                HStack {
                    TextField("Type something", text: $newText).textFieldStyle(.roundedBorder).accessibilityIdentifier("editorTextField")
                        .submitLabel(.done).onSubmit(addText)
                    Button("Add", action: addText)
                    .buttonStyle(.borderedProminent).disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                swatches
                HStack {
                    Image(systemName: "textformat.size.smaller")
                    Slider(value: $textSize, in: 0.03...0.2) { Text("Text size") }
                    Image(systemName: "textformat.size.larger")
                }
                if !edit.labels.isEmpty { Text("Drag the handle under the text to move it").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 24)
        }
    }

    private func addText() {
        let t = newText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        change { $0.labels.append(PhotoEdit.Label(text: t, position: CGPoint(x: 0.5, y: 0.5), size: textSize, ink: ink)) }
        newText = ""
    }

    private var effectsPanel: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(PhotoEffect.Group.allCases) { g in
                        Button(g.rawValue) { effectGroup = g }
                            .buttonStyle(.bordered).controlSize(.small).tint(g == effectGroup ? Color.accentColor : .gray)
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(effectGroup.effects) { fx in
                        let on = edit.effects.contains { $0.effect == fx }
                        Button { toggle(fx) } label: {
                            VStack(spacing: 4) {
                                EffectThumb(source: small, effect: fx)
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.accentColor : .clear, lineWidth: 3))
                                Text(fx.rawValue).font(.caption2).lineLimit(1).frame(width: 82)
                            }
                        }
                        .buttonStyle(.plain).accessibilityLabel(fx.rawValue).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden).frame(height: 96).id(effectGroup)
            if let fx = activeEffect, let i = edit.effects.firstIndex(where: { $0.effect == fx }) {
                HStack {
                    Text(fx.rawValue).font(.caption).frame(width: 84, alignment: .leading).lineLimit(1)
                    Slider(value: Binding(get: { edit.effects.indices.contains(i) ? edit.effects[i].amount : 0 },
                                          set: { if edit.effects.indices.contains(i) { edit.effects[i].amount = $0 } }), in: 0.05...1) {
                        Text("Effect strength")
                    } onEditingChanged: { if $0 { history.append(edit) } }
                    Button("Clear") { change { $0.effects = [] }; activeEffect = nil }.font(.caption).accessibilityIdentifier("clearEffects")
                }
                .padding(.horizontal, 20)
            } else {
                Text("Tap an effect. You can stack several.").font(.caption).foregroundStyle(.secondary).frame(height: 30)
            }
        }
    }

    private func toggle(_ fx: PhotoEffect) {
        let on = edit.effects.contains { $0.effect == fx }
        change { e in
            if on { e.effects.removeAll { $0.effect == fx } } else { e.effects.append(.init(effect: fx, amount: 0.85)) }
        }
        activeEffect = on ? edit.effects.last?.effect : fx
    }

    private var swatches: some View {
        HStack(spacing: 14) {
            ForEach(Array(PhotoEdit.Ink.palette.enumerated()), id: \.offset) { i, c in
                Button { ink = c } label: {
                    Circle().fill(Color(cgColor: c.cg)).frame(width: 30, height: 30)
                        .overlay(Circle().strokeBorder(ink == c ? Color.accentColor : .gray.opacity(0.6), lineWidth: ink == c ? 3 : 1))
                }
                .buttonStyle(.plain).accessibilityLabel(["White", "Black", "Red", "Yellow", "Green", "Blue", "Purple"][i])
            }
        }
    }

    private func setAspect(_ ratio: Double) {
        guard let full else { return }
        let turned = edit.quarterTurns % 2 != 0
        let w = Double(turned ? full.height : full.width), h = Double(turned ? full.width : full.height)
        let current = w / h
        let cw = ratio < current ? ratio / current : 1, ch = ratio < current ? 1 : current / ratio
        change { $0.crop = CGRect(x: (1 - cw) / 2, y: (1 - ch) / 2, width: cw, height: ch) }
    }

    private func setBackground(_ b: PhotoEdit.Background) async {
        message = nil
        if b != .keep, mask == nil {
            guard let full else { return }
            working = true
            defer { working = false }
            do { mask = try await PhotoEditRenderer.subjectMask(of: full) } catch {
                message = (error as? LuminaError)?.errorDescription ?? "Background tools aren't available for this photo on this device."
                return
            }
        }
        change { $0.background = b }
    }

    private func setHideFaces(_ on: Bool) async {
        message = nil
        if on, faces == nil {
            guard let full else { return }
            working = true
            defer { working = false }
            do { faces = try await PhotoEditRenderer.faces(in: full) } catch {
                message = "Face detection isn't available on this device."
                return
            }
        }
        if on, faces?.isEmpty == true { message = "No faces were found in this photo."; return }
        change { $0.hideFaces = on }
    }

    private func load() async {
        do {
            let repo = model.deps.repository, id = photoID
            let url = try await repo.exportFile(for: id, allowNetwork: true)
            let images = try await Task.detached {
                defer { try? FileManager.default.removeItem(at: url) }
                return (try PhotoEditRenderer.load(url, maxPixel: 4096), try PhotoEditRenderer.load(url, maxPixel: 1200))
            }.value
            full = images.0; small = images.1
        } catch {
            model.report(error); dismiss()
        }
    }

    private func renderPreview() async {
        guard let small else { return }
        let e = comparing ? PhotoEdit() : edit, m = mask, f = faces ?? [], cropping = tool == .crop
        let out = await Task.detached(priority: .userInitiated) {
            try? PhotoEditRenderer.render(small, edit: e, mask: m, faces: f, applyCrop: !cropping, overlays: !cropping)
        }.value
        if !Task.isCancelled, let out { preview = out }
    }

    private func renderFull() async throws -> Data {
        guard let full else { throw LuminaError.imageDecodeFailed }
        let e = edit, m = mask, f = faces ?? []
        return try await Task.detached(priority: .userInitiated) {
            try PhotoEditRenderer.encode(try PhotoEditRenderer.render(full, edit: e, mask: m, faces: f), transparent: e.background == .remove)
        }.value
    }

    private func save() async {
        addText()
        working = true
        defer { working = false }
        do {
            let data = try await renderFull()
            _ = try model.deps.captures.add(image: data)
            await model.refresh()
            if model.prefs.scanningEnabled { model.startAnalysis() }
            dismiss(); onSaved()
        } catch { message = error.localizedDescription }
    }

    private func shareEdited() async {
        addText()
        working = true
        defer { working = false }
        do {
            let data = try await renderFull()
            let dir = URL.temporaryDirectory.appending(path: "LuminaShare/\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appending(path: edit.background == .remove ? "Lumina.png" : "Lumina.jpg")
            try data.write(to: url)
            share = ShareItems(urls: [url])
        } catch { message = error.localizedDescription }
    }
}

private struct EffectThumb: View {
    let source: CGImage?
    let effect: PhotoEffect
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } else { Color.gray.opacity(0.3) }
        }
        .frame(width: 82, height: 76).clipShape(RoundedRectangle(cornerRadius: 10))
        .task(id: source.map { $0.width }) {
            guard let source else { return }
            let fx = effect
            image = await Task.detached {
                let ci = CIImage(cgImage: source)
                let k = 260 / max(ci.extent.width, ci.extent.height)
                let tiny = ci.transformed(by: CGAffineTransform(scaleX: k, y: k))
                let ctx = PhotoEditRenderer.context
                guard let base = ctx.createCGImage(tiny, from: tiny.extent.integral) else { return nil }
                let input = CIImage(cgImage: base)
                return ctx.createCGImage(fx.apply(to: input, amount: 1), from: input.extent)
            }.value
        }
    }
}

private struct LookThumb: View {
    let source: CGImage?
    let look: PhotoEdit.Look
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } else { Color.gray.opacity(0.3) }
        }
        .frame(width: 92, height: 112).clipShape(RoundedRectangle(cornerRadius: 12))
        .task(id: source.map { $0.width }) {
            guard let source else { return }
            let l = look
            image = await Task.detached {
                var e = PhotoEdit(); e.look = l
                return try? PhotoEditRenderer.render(source, edit: e, mask: nil, faces: [])
            }.value
        }
    }
}
#endif
