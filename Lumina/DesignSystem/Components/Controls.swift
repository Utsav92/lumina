import SwiftUI

struct SearchBar: View {
    @Binding var text: String
    var prompt = "Search your photos"
    var onSubmit: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit(onSubmit)
                .accessibilityIdentifier("searchField")
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .luminaGlass()
    }
}

struct FilterChip: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 13).padding(.vertical, 8)
            .foregroundStyle(isOn ? .white : .primary)
            .background(isOn ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(.quaternary), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.glassProminent)
            }
        }
    }
}

struct PermissionView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        switch model.access {
        case .notDetermined:
            EmptyStateView(symbol: "photo.badge.plus", title: "Allow photo access", message: "Lumina analyzes your library on this device. Nothing is uploaded.", actionTitle: "Continue") {
                Task { await model.requestAccess() }
            }
        case .restricted:
            EmptyStateView(symbol: "lock.shield", title: "Photo access is restricted", message: "Screen Time or a device profile is blocking access to Photos.")
        default:
            EmptyStateView(symbol: "photo.badge.exclamationmark", title: "Photo access is off", message: "You can allow full or limited access in Settings.", actionTitle: "Open Settings") {
                SystemSettings.openPhotoPermissions()
            }
        }
    }
}

struct CircularProgressView: View {
    let fraction: Double
    var size: CGFloat = 64
    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: size * 0.11)
            Circle().trim(from: 0, to: fraction)
                .stroke(Theme.gradient, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                .font(.system(size: size * 0.24, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
    }
}

struct StorageProgressBar: View {
    struct Segment: Identifiable { var id: String { label }; let label: String; let bytes: Int64; let color: Color }
    let segments: [Segment]
    let total: Int64
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(segments.filter { $0.bytes > 0 }) { s in
                        Rectangle().fill(s.color).frame(width: max(3, g.size.width * CGFloat(Double(s.bytes) / Double(max(total, 1)))))
                    }
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(height: 14).clipShape(Capsule()).accessibilityHidden(true)
            ForEach(segments) { s in
                HStack {
                    Circle().fill(s.color).frame(width: 9, height: 9)
                    Text(s.label)
                    Spacer()
                    Text(s.bytes.byteString).foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct FloatingActionBar<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 18) { content }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .luminaGlass()
            .padding(.bottom, 8)
    }
}

struct PhotoSelectionToolbar: View {
    let count: Int
    let onShare: () -> Void
    let onAlbum: () -> Void
    let onMemory: () -> Void
    let onDelete: () -> Void
    var body: some View {
        FloatingActionBar {
            Text("\(count) selected").font(.subheadline.weight(.semibold)).monospacedDigit()
            Group {
                Button("Share", systemImage: "square.and.arrow.up", action: onShare)
                Button("Add to new album", systemImage: "rectangle.stack.badge.plus", action: onAlbum)
                Button("Make a memory", systemImage: "play.rectangle", action: onMemory)
                Button("Delete", systemImage: "trash", role: .destructive, action: onDelete).tint(.luminaDestructive)
            }
            .labelStyle(.iconOnly).font(.title3).disabled(count == 0)
        }
    }
}
