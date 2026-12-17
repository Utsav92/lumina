import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onFinish: () -> Void
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                Group {
                    switch page {
                    case 0: WelcomePage()
                    case 1: IntelligencePage()
                    case 2: PrivacyPage()
                    case 3: AccessPage()
                    default: AnalysisPage()
                    }
                }
                .frame(maxWidth: 520)
                .padding(28)
                .frame(maxWidth: .infinity)
                .transition(.opacity)
            }
            HStack(spacing: 7) {
                ForEach(0..<5, id: \.self) { i in
                    Capsule().fill(i == page ? Color.luminaPrimary : Color.secondary.opacity(0.25)).frame(width: i == page ? 22 : 7, height: 7)
                }
            }
            .accessibilityHidden(true)
            HStack {
                if page > 0 { Button("Back") { move(-1) }.buttonStyle(.glass) }
                Spacer()
                Button(page == 0 ? "Get Started" : page == 4 ? "Open Lumina" : "Continue") {
                    if page == 4 { onFinish() } else { move(1) }
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("onboardingNext")
            }
            .controlSize(.large)
            .padding(24)
            .frame(maxWidth: 560)
        }
        .background(LinearGradient(colors: [.luminaPrimary.opacity(0.16), .luminaSecondary.opacity(0.06), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        #if os(macOS)
        .frame(minWidth: 620, minHeight: 640)
        #endif
    }

    private func move(_ d: Int) {
        withAnimation(Motion.spring(reduce: reduceMotion)) { page = min(4, max(0, page + d)) }
    }
}

private struct PageHeader: View {
    let symbol: String, title: String, subtitle: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 54)).foregroundStyle(Theme.gradient).accessibilityHidden(true)
            Text(title).font(.system(.largeTitle, design: .rounded, weight: .bold)).multilineTextAlignment(.center)
            Text(subtitle).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}

private struct FeatureRow: View {
    let symbol: String, title: String, detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.luminaPrimary).frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14).luminaCard()
        .accessibilityElement(children: .combine)
    }
}

private struct WelcomePage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let tiles = ["mountain.2.fill", "dog.fill", "sunset.fill", "fork.knife", "camera.macro", "beach.umbrella.fill"]
    @State private var appeared = false
    var body: some View {
        VStack(spacing: 28) {
            // Illustrated collage: no user photos exist before permission is granted.
            ZStack {
                ForEach(Array(tiles.enumerated()), id: \.offset) { i, s in
                    let a = Double(i) / Double(tiles.count) * 2 * .pi
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hue: 0.58 + Double(i) * 0.04, saturation: 0.6, brightness: 1), .luminaPrimary], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 86, height: 108)
                        .overlay(Image(systemName: s).font(.title).foregroundStyle(.white))
                        .rotationEffect(.degrees(appeared ? sin(a) * 16 : 0))
                        .offset(x: appeared ? cos(a) * 112 : 0, y: appeared ? sin(a) * 96 : 0)
                        .shadow(color: .black.opacity(0.14), radius: 10, y: 6)
                }
                Image(systemName: "camera.aperture").font(.system(size: 72, weight: .light)).foregroundStyle(Theme.gradient)
                    .padding(22).background(.background, in: Circle()).shadow(radius: 16)
            }
            .frame(height: 330)
            .accessibilityHidden(true)
            .onAppear { withAnimation(Motion.spring(reduce: reduceMotion)?.delay(0.15)) { appeared = true } }
            VStack(spacing: 10) {
                Text("Lumina").font(.system(.title3, design: .rounded, weight: .semibold)).foregroundStyle(Color.luminaPrimary)
                Text("Your memories, intelligently organized.").font(.system(.largeTitle, design: .rounded, weight: .bold)).multilineTextAlignment(.center)
                Text("Search by what's in a photo, clear out duplicates, and rediscover trips. All on your device.").foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }
}

private struct IntelligencePage: View {
    var body: some View {
        VStack(spacing: 14) {
            PageHeader(symbol: "sparkles", title: "Quietly intelligent", subtitle: "Lumina looks at your library so you don't have to.").padding(.bottom, 10)
            FeatureRow(symbol: "magnifyingglass", title: "Smart search", detail: "“Receipts from January” or “my favorite photos from 2025”.")
            FeatureRow(symbol: "square.on.square", title: "Duplicate detection", detail: "Exact copies, look-alikes and burst moments, grouped for you to review.")
            FeatureRow(symbol: "square.grid.2x2", title: "Automatic categories", detail: "Pets, food, nature, documents and more. Correct anything it gets wrong.")
        }
    }
}

private struct PrivacyPage: View {
    var body: some View {
        VStack(spacing: 14) {
            PageHeader(symbol: "lock.shield", title: "Private by design", subtitle: "Your library stays yours.").padding(.bottom, 10)
            FeatureRow(symbol: "cpu", title: "On-device analysis", detail: "Vision and Core ML run here. Photos are never sent to an AI service.")
            FeatureRow(symbol: "photo.on.rectangle", title: "You choose access", detail: "Grant your full library or just selected photos. Deleting always asks first.")
            FeatureRow(symbol: "internaldrive", title: "Local metadata", detail: "Lumina stores references and analysis results, not copies. Recognized text is encrypted.")
            FeatureRow(symbol: "icloud.slash", title: "Sync is optional", detail: "Off by default. Face data and recognized text are never synced.")
        }
    }
}

private struct AccessPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 20) {
            PageHeader(symbol: "photo.stack", title: "Photo access", subtitle: "Lumina needs to read your library to organize it.")
            switch model.access {
            case .notDetermined:
                Button("Allow Photo Access") { Task { await model.requestAccess() } }.buttonStyle(.glassProminent).controlSize(.large)
            case .full:
                Label("Full access granted", systemImage: "checkmark.circle.fill").foregroundStyle(Color.luminaSuccess)
            case .limited:
                Label("Limited access granted", systemImage: "checkmark.circle").foregroundStyle(Color.luminaWarning)
                #if os(iOS)
                Button("Update selected photos") { SystemSettings.presentLimitedPicker() }.buttonStyle(.glass)
                #endif
            case .denied, .restricted:
                Label("Access is off", systemImage: "xmark.circle.fill").foregroundStyle(Color.luminaDestructive)
                Button("Open Settings") { SystemSettings.openPhotoPermissions() }.buttonStyle(.glass)
            }
        }
    }
}

private struct AnalysisPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 20) {
            PageHeader(symbol: "wand.and.stars", title: "First look", subtitle: "You can start using Lumina right away. Analysis continues while the app is open.")
            if !model.access.canRead {
                Text("Analysis will start once you allow photo access.").foregroundStyle(.secondary)
            } else {
                AnalysisStatusCard()
            }
        }
        .task { if model.access.canRead { model.startAnalysis() } }
    }
}

struct AnalysisStatusCard: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let analyzed = model.photos.filter { !$0.stages.isEmpty }.count
        let p = model.progress
        let running = model.isAnalyzing
        VStack(spacing: 14) {
            HStack(spacing: 16) {
                CircularProgressView(fraction: running ? p.fraction : model.photos.isEmpty ? 0 : Double(analyzed) / Double(model.photos.count))
                VStack(alignment: .leading, spacing: 4) {
                    if running {
                        Text(p.state == .paused ? "Analysis paused" : "Analyzing your library").font(.headline)
                        Text("\(p.analyzed) analyzed · \(p.remaining) remaining").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    } else {
                        Text("\(analyzed) of \(model.photos.count) analyzed").font(.headline)
                    }
                    if p.cloudOnly > 0 { Text("\(p.cloudOnly) in iCloud only (not downloaded)").font(.caption).foregroundStyle(.secondary) }
                    if p.failed > 0 { Text("\(p.failed) couldn't be fully analyzed").font(.caption).foregroundStyle(Color.luminaWarning) }
                }
                Spacer(minLength: 0)
            }
            let cats = Set(model.photos.flatMap { $0.categories(threshold: model.prefs.confidenceThreshold) }).sorted { $0.rawValue < $1.rawValue }
            if !cats.isEmpty {
                Text("Found so far: " + cats.map(\.title).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                if running {
                    Button(p.state == .paused ? "Resume" : "Pause", systemImage: p.state == .paused ? "play.fill" : "pause.fill") { model.togglePause() }
                } else {
                    Button("Scan now", systemImage: "arrow.clockwise") { model.prefs.scanningEnabled = true; model.startAnalysis() }
                }
                Spacer()
            }
            .buttonStyle(.glass)
        }
        .padding(16).luminaCard()
    }
}
