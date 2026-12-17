import Foundation

/// Maps raw classifier identifiers (Vision taxonomy or a custom model) to Lumina categories.
struct CategoryMapper: Sendable {
    static let keywords: [PhotoCategory: Set<String>] = [
        .people: ["people", "person", "adult", "child", "baby", "crowd", "portrait"],
        .animals: ["animal", "mammal", "pet", "horse", "cow", "sheep", "rabbit", "canine", "feline", "reptile", "fish"],
        .dogs: ["dog", "puppy", "retriever", "terrier", "poodle", "beagle"],
        .cats: ["cat", "kitten"],
        .food: ["food", "meal", "fruit", "vegetable", "dessert", "drink", "pizza", "bread", "cake", "coffee", "sushi", "salad"],
        .nature: ["outdoor", "land", "forest", "tree", "plant", "grass", "lake", "river", "waterfall", "sky", "cloudy", "foliage"],
        .mountains: ["mountain", "hill", "canyon", "cliff", "volcano"],
        .beaches: ["beach", "shore", "coast", "ocean", "sand", "surf"],
        .sunsets: ["sunset", "sunrise"],
        .architecture: ["building", "architecture", "house", "skyscraper", "bridge", "castle", "tower", "church", "structure", "arch"],
        .vehicles: ["vehicle", "car", "automobile", "truck", "bus", "motorcycle", "bicycle", "train", "boat", "airplane"],
        .flowers: ["flower", "blossom", "bouquet", "rose", "tulip", "daisy", "sunflower"],
        .travel: ["airplane", "airport", "luggage", "monument", "landmark", "cityscape", "harbor", "hotel"],
        .documents: ["document", "printed", "text", "handwriting", "book", "newspaper", "whiteboard", "menu"],
        .screenshots: ["screenshot"],
        .receipts: ["receipt"],
        .technology: ["computer", "laptop", "phone", "electronics", "screen", "keyboard", "television", "camera"],
        .sports: ["sport", "ball", "soccer", "basketball", "tennis", "baseball", "golf", "ski", "skiing", "surfing", "gym"],
        .wildlife: ["bird", "bear", "deer", "elephant", "lion", "tiger", "giraffe", "zebra", "monkey", "wildlife"],
        .fashion: ["clothing", "apparel", "dress", "shoe", "footwear", "handbag", "jewelry", "hat"],
        .night: ["night", "fireworks", "moon", "aurora", "stars"],
    ]

    private let lookup: [String: [PhotoCategory]]

    init(keywords: [PhotoCategory: Set<String>] = CategoryMapper.keywords) {
        var m: [String: [PhotoCategory]] = [:]
        for (c, words) in keywords { for w in words { m[w, default: []].append(c) } }
        lookup = m
    }

    /// "golden_retriever" matches on whole tokens, so "cat" never matches "education".
    func categories(for label: String) -> Set<PhotoCategory> {
        var out = Set<PhotoCategory>()
        for token in label.lowercased().split(whereSeparator: { !$0.isLetter }) {
            var t = String(token)
            if lookup[t] == nil, t.hasSuffix("s") { t.removeLast() }
            out.formUnion(lookup[t] ?? [])
        }
        return out
    }

    func tags(from observations: [(label: String, confidence: Double)], floor: Double = 0.1) -> [TagInfo] {
        var out: [TagInfo] = []
        for o in observations where o.confidence >= floor {
            let cats = categories(for: o.label)
            if cats.isEmpty { out.append(TagInfo(label: o.label, confidence: o.confidence, category: nil, isUserAssigned: false)) }
            for c in cats { out.append(TagInfo(label: o.label, confidence: o.confidence, category: c, isUserAssigned: false)) }
        }
        return out
    }
}
