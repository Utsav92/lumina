import SwiftUI

struct AlbumCard: View {
    let title: String
    let count: Int
    let coverID: String?
    var symbol = "photo"
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let coverID { PhotoThumbnail(id: coverID) }
                else { Rectangle().fill(.quaternary).overlay(Image(systemName: symbol).font(.largeTitle).foregroundStyle(.secondary)) }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text("\(count) item\(count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct SmartAlbumCard: View {
    let album: SmartAlbumInfo
    let photos: [IndexedPhoto]
    var body: some View {
        AlbumCard(title: album.title, count: photos.count, coverID: photos.first?.id, symbol: "gearshape.2")
    }
}

struct CategoryCard: View {
    let category: PhotoCategory
    let count: Int
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: category.symbol)
                .font(.title3).foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Theme.gradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading) {
                Text(category.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("\(count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .luminaCard()
        .accessibilityElement(children: .combine)
    }
}

struct AIInsightCard: View {
    let value: String
    let label: String
    let symbol: String
    var tint: Color = .luminaPrimary
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.title3).foregroundStyle(tint)
            Text(value).font(.luminaNumber).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .luminaCard()
        .accessibilityElement(children: .combine)
    }
}

struct FaceGroupCard: View {
    let person: PersonInfo
    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let id = person.coverPhotoID { PhotoThumbnail(id: id) }
                else { Image(systemName: "person.fill") }
            }
            .frame(width: 92, height: 92)
            .clipShape(Circle())
            Text(person.name).font(.caption.weight(.medium)).lineLimit(1)
            Text("\(person.faces.count)").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(width: 104)
        .opacity(person.isHidden ? 0.45 : 1)
        .accessibilityElement(children: .combine)
    }
}

struct DuplicateComparisonCard: View {
    @Environment(AppModel.self) private var model
    let set: DuplicateSet
    @Binding var selection: Set<String>
    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(set.members) { m in
                    if let p = model.byID[m.id] { column(p, m) }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func column(_ p: IndexedPhoto, _ m: DuplicateSet.Member) -> some View {
        let chosen = selection.contains(p.id)
        return Button {
            if selection.remove(p.id) == nil { selection.insert(p.id) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                PhotoThumbnail(id: p.id)
                    .frame(width: 156, height: 156)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(chosen ? Color.luminaDestructive : .clear, lineWidth: 3))
                    .overlay(alignment: .topLeading) {
                        if p.id == set.recommendedID {
                            Text("Suggested keep").font(.caption2.weight(.bold)).foregroundStyle(.white)
                                .padding(.horizontal, 7).padding(.vertical, 4).background(Color.luminaSuccess, in: Capsule()).padding(6)
                        }
                    }
                Label(chosen ? "Selected to delete" : "Keeping", systemImage: chosen ? "trash.circle.fill" : "checkmark.circle")
                    .font(.caption.weight(.semibold)).foregroundStyle(chosen ? Color.luminaDestructive : .secondary)
                Group {
                    Text(p.asset.creationDate.formatted(date: .abbreviated, time: .shortened))
                    Text(verbatim: "\(p.asset.width) × \(p.asset.height)")
                    Text(p.measuredBytes.map { $0.byteString } ?? "~\(p.asset.estimatedBytes.byteString) (estimate)")
                    Text(p.qualityScore.map { "Quality \(Int($0))/100" } ?? "Quality not analyzed")
                    Text(m.id == set.recommendedID ? "Reference" : "\(Int(m.similarity * 100))% similar")
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 156, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("duplicate-\(p.id)")
    }
}
