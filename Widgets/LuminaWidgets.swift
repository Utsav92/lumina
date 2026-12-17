import WidgetKit
import SwiftUI

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping @Sendable (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: WidgetSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<SnapshotEntry>) -> Void) {
        completion(Timeline(entries: [SnapshotEntry(date: .now, snapshot: WidgetSnapshot.load())], policy: .after(.now.addingTimeInterval(3600))))
    }
}

private struct PhotoWidgetView: View {
    let snapshot: WidgetSnapshot?
    let image: Data?
    let title: String
    let empty: String
    var body: some View {
        VStack(alignment: .leading) {
            Spacer()
            if snapshot?.locked == true {
                Label("Locked", systemImage: "lock.fill").font(.headline)
            } else {
                Text(title).font(.headline)
                if image == nil { Text(empty).font(.caption) }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .containerBackground(for: .widget) {
            if snapshot?.locked != true, let image, let ui = UIImage(data: image) {
                Image(uiImage: ui).resizable().scaledToFill().overlay(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom))
            } else {
                LinearGradient(colors: [Color(red: 0.22, green: 0.52, blue: 1), Color(red: 0.41, green: 0.34, blue: 0.96)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

struct PhotoOfDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PhotoOfDay", provider: SnapshotProvider()) { e in
            PhotoWidgetView(snapshot: e.snapshot, image: e.snapshot?.photoOfDay, title: "Photo of the Day", empty: "Open Lumina to pick one")
        }
        .configurationDisplayName("Photo of the Day").description("A photo from your library, new each day.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct OnThisDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OnThisDay", provider: SnapshotProvider()) { e in
            PhotoWidgetView(snapshot: e.snapshot, image: e.snapshot?.onThisDay, title: "On This Day", empty: "No photos from this date yet")
                .widgetURL(URL(string: "lumina://home"))
        }
        .configurationDisplayName("On This Day").description("Photos taken on this date in earlier years.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct FeaturedMemoryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FeaturedMemory", provider: SnapshotProvider()) { e in
            PhotoWidgetView(snapshot: e.snapshot, image: e.snapshot?.memoryImage, title: e.snapshot?.memoryTitle ?? "Featured Memory", empty: "Create a memory in Lumina")
                .widgetURL(URL(string: "lumina://memories"))
        }
        .configurationDisplayName("Featured Memory").description("Your most recent Lumina memory.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct AnalysisProgressWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AnalysisProgress", provider: SnapshotProvider()) { e in
            let s = e.snapshot
            VStack(spacing: 8) {
                if let s, s.total > 0 {
                    Gauge(value: Double(s.analyzed), in: 0...Double(s.total)) {
                        Image(systemName: "sparkles")
                    } currentValueLabel: {
                        Text((Double(s.analyzed) / Double(s.total)).formatted(.percent.precision(.fractionLength(0))))
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    Text("\(s.analyzed) of \(s.total)").font(.caption).foregroundStyle(.secondary)
                } else {
                    Image(systemName: "sparkles").font(.title)
                    Text("Open Lumina to start").font(.caption).multilineTextAlignment(.center)
                }
            }
            .containerBackground(.fill.tertiary, for: .widget)
            .widgetURL(URL(string: "lumina://home"))
        }
        .configurationDisplayName("Library Analysis").description("How much of your library Lumina has analyzed.")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct LuminaWidgetBundle: WidgetBundle {
    var body: some Widget {
        PhotoOfDayWidget()
        OnThisDayWidget()
        FeaturedMemoryWidget()
        AnalysisProgressWidget()
    }
}
