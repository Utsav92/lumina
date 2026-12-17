import SwiftUI

struct ShareItems: Identifiable {
    let id = UUID()
    let urls: [URL]
}

#if os(iOS)
/// The system share sheet itself, so sharing is one tap: Messages, WhatsApp, Mail, AirDrop, Save…
struct ShareFilesSheet: UIViewControllerRepresentable {
    let items: ShareItems
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items.urls, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#else
struct ShareFilesSheet: View {
    @Environment(\.dismiss) private var dismiss
    let items: ShareItems
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "square.and.arrow.up.circle.fill").font(.system(size: 56)).foregroundStyle(Theme.gradient)
            Text(items.urls.count == 1 ? "1 item is ready" : "\(items.urls.count) items are ready").font(.luminaSection)
            Text("Original files can contain location metadata.").font(.footnote).foregroundStyle(.secondary)
            ShareLink(items: items.urls) { Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: 260) }
                .buttonStyle(.glassProminent).controlSize(.large)
            Button("Cancel") { dismiss() }
        }
        .padding(32)
        .presentationDetents([.medium])
        #if os(macOS)
        .frame(width: 380)
        #endif
    }
}
#endif
