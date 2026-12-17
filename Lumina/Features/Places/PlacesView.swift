import SwiftUI
import MapKit

struct PhotoCluster: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let photos: [IndexedPhoto]

    /// Grid clustering: cell size follows the visible span, so pins split as you zoom in.
    static func make(_ photos: [IndexedPhoto], span: Double) -> [PhotoCluster] {
        let cell = max(span / 8, 0.0005)
        let groups = Dictionary(grouping: photos.filter { $0.asset.coordinate != nil }) { p in
            "\(Int((p.asset.latitude ?? 0) / cell))|\(Int((p.asset.longitude ?? 0) / cell))"
        }
        return groups.map { key, ps in
            let lat = ps.compactMap(\.asset.latitude).reduce(0, +) / Double(ps.count), lon = ps.compactMap(\.asset.longitude).reduce(0, +) / Double(ps.count)
            return PhotoCluster(id: key, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), photos: ps)
        }
    }
}

struct PlacesView: View {
    enum Mode: String, CaseIterable, Identifiable { case map = "Map", satellite = "Satellite", cities = "Cities", countries = "Regions", timeline = "Timeline"; var id: String { rawValue } }
    @Environment(AppModel.self) private var model
    @State private var mode: Mode = .map
    @State private var span: Double = 90
    @State private var selected: PhotoCluster?
    @State private var resolving = false
    @AppStorage("placeNames") private var placeNames = false

    private var located: [IndexedPhoto] { model.photos.filter { $0.asset.coordinate != nil } }

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $mode) { ForEach(Mode.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).padding()
            if located.isEmpty {
                EmptyStateView(symbol: "mappin.slash", title: "No locations", message: "None of the photos Lumina can see contain GPS metadata.").frame(maxHeight: .infinity)
            } else {
                switch mode {
                case .map, .satellite: map
                case .cities: list { $0 }
                case .countries: list { $0.components(separatedBy: ", ").last ?? $0 }
                case .timeline: timeline
                }
            }
        }
        .navigationTitle("Places")
        .sheet(item: $selected) { c in
            NavigationStack {
                PhotoCollectionView(title: c.photos.first?.locationName ?? "\(c.photos.count) photos", photos: c.photos)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { selected = nil } } }
            }
            #if os(macOS)
            .frame(width: 620, height: 520)
            #endif
        }
        .task(id: placeNames) {
            guard placeNames else { return }
            resolving = true; await model.resolvePlaces(); resolving = false
        }
    }

    private var map: some View {
        Map {
            ForEach(PhotoCluster.make(located, span: span)) { c in
                Annotation(c.photos.count == 1 ? "" : "\(c.photos.count)", coordinate: c.coordinate) {
                    Button { open(c) } label: {
                        PhotoThumbnail(id: c.photos[0].id, maxPixel: 160)
                            .frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white, lineWidth: 2)).shadow(radius: 4)
                    }
                    .buttonStyle(.plain).accessibilityLabel("\(c.photos.count) photos")
                }
            }
        }
        .mapStyle(mode == .satellite ? .hybrid : .standard)
        .onMapCameraChange(frequency: .onEnd) { span = $0.region.span.longitudeDelta }
    }

    private func open(_ c: PhotoCluster) {
        if c.photos.count == 1, let p = c.photos.first { model.viewer = ViewerRequest(ids: [p.id], start: p.id) } else { selected = c }
    }

    private func list(_ key: @escaping (String) -> String) -> some View {
        List {
            if !placeNames {
                Section {
                    Text("To name places, Lumina sends photo coordinates (not photos) to Apple's geocoding service. This is off until you allow it.").font(.callout)
                    Button("Look up place names") { placeNames = true }
                }
            } else if resolving {
                Section { HStack { ProgressView(); Text("Looking up places, a few at a time…") } }
            }
            let named = Dictionary(grouping: located.filter { $0.locationName != nil }) { key($0.locationName ?? "") }
            Section {
                ForEach(named.keys.sorted(), id: \.self) { name in
                    let ps = named[name] ?? []
                    Button {
                        selected = PhotoCluster(id: name, coordinate: ps.first?.asset.coordinate ?? CLLocationCoordinate2D(), photos: ps)
                    } label: { LabeledContent(name, value: "\(ps.count)") }
                }
            }
        }
    }

    private var timeline: some View {
        List {
            let events = MemoryBuilder.events(located).reversed()
            ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                Button { selected = PhotoCluster(id: e[0].id, coordinate: e[0].asset.coordinate ?? CLLocationCoordinate2D(), photos: e) } label: {
                    HStack {
                        PhotoThumbnail(id: e[0].id, maxPixel: 160).frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading) {
                            Text(MemoryBuilder.dominantLocation(e) ?? String(format: "%.2f, %.2f", e[0].asset.latitude ?? 0, e[0].asset.longitude ?? 0)).font(.headline)
                            Text("\(e[0].asset.creationDate.formatted(date: .abbreviated, time: .omitted)) · \(e.count) photo\(e.count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}
