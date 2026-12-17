import Foundation
import FoundationModels
import os

/// What the assistant wants the UI to do. There is deliberately no delete case.
enum AssistantAction: Sendable, Equatable {
    case showSearch(String)
    case showDuplicates
    case showLowQuality
    case showStorage
    case showLargestVideos
    case proposeSmartAlbum(title: String, query: String)
    case proposeMemory(query: String)

    var needsConfirmation: Bool {
        switch self {
        case .proposeSmartAlbum, .proposeMemory: true
        default: false
        }
    }
}

enum CommandParser {
    static func parse(_ input: String) -> AssistantAction {
        let t = input.lowercased()
        func has(_ words: String...) -> Bool { words.contains { t.contains($0) } }
        if has("duplicate") { return .showDuplicates }
        if has("blurry", "blurred", "low quality", "low-quality") { return .showLowQuality }
        if has("largest video", "biggest video", "large video") { return .showLargestVideos }
        if has("storage", "space am i", "how big") { return .showStorage }
        let subject = subject(of: input)
        if has("create", "make"), has("memory") { return .proposeMemory(query: subject) }
        if has("create", "make"), has("album") {
            return .proposeSmartAlbum(title: subject.isEmpty ? "New Smart Album" : subject.capitalized, query: subject)
        }
        return .showSearch(input)
    }

    static func subject(of input: String) -> String {
        var s = input
        for p in [#"(?i)^\s*(please\s+)?(create|make)\s+(me\s+)?(an?\s+)?(smart\s+)?(album|memory)\s*(of|from|with|for)?\s*"#, #"[.!?]+$"#] {
            s = s.replacingOccurrences(of: p, with: "", options: .regularExpression)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func validate(_ action: AssistantAction) -> AssistantAction? {
        func clean(_ s: String) -> String? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty || t.count > 300 ? nil : t
        }
        switch action {
        case .showSearch(let q): return clean(q).map { .showSearch($0) }
        case .proposeSmartAlbum(let t, let q):
            guard let t = clean(t), t.count <= 80, let q = clean(q) else { return nil }
            return .proposeSmartAlbum(title: t, query: q)
        case .proposeMemory(let q): return clean(q).map { .proposeMemory(query: $0) }
        default: return action
        }
    }

    /// Turns a parsed query into a saved-album rule. nil if nothing structured was understood.
    static func rule(for query: String, parser: QueryParser = QueryParser()) -> AlbumRule? {
        let q = parser.parse(query)
        var parts: [AlbumRule] = []
        if !q.categories.isEmpty {
            let cats = q.categories.sorted { $0.rawValue < $1.rawValue }.map { AlbumRule.category($0) }
            parts.append(cats.count == 1 ? cats[0] : .any(cats))
        }
        if let r = q.dateRange { parts.append(.dateBetween(r.lowerBound, r.upperBound)) }
        if let l = q.location { parts.append(.location(l)) }
        if q.favoritesOnly { parts.append(.favorite) }
        if let m = q.mediaType { parts.append(.media(m)) }
        if let s = q.textContains { parts.append(.textContains(s)) }
        if query.lowercased().contains("best") { parts.append(.minQuality(65)) }
        return parts.isEmpty ? nil : .all(parts)
    }
}

/// Collects the actions requested by model tool calls during one turn.
final class ActionRecorder: Sendable {
    private let actions = OSAllocatedUnfairLock<[AssistantAction]>(initialState: [])
    func record(_ a: AssistantAction) -> String {
        guard let valid = CommandParser.validate(a) else { return "Rejected: invalid parameters." }
        actions.withLock { $0.append(valid) }
        return valid.needsConfirmation ? "Prepared. The user must confirm it in the app before anything is saved." : "Shown to the user."
    }
    func drain() -> [AssistantAction] { actions.withLock { a in defer { a = [] }; return a } }
}

@Generable struct QueryArguments {
    @Guide(description: "Short photo search phrase, e.g. 'beach photos last summer'") var query: String
}
@Generable struct NoArguments {}
@Generable struct AlbumArguments {
    @Guide(description: "Album title") var title: String
    @Guide(description: "What belongs in it, e.g. 'best nature photos 2025'") var query: String
}

struct SearchPhotosTool: Tool {
    let recorder: ActionRecorder
    let name = "SearchPhotos"
    let description = "Show photos matching a description, category or text."
    func call(arguments: QueryArguments) async throws -> String { recorder.record(.showSearch(arguments.query)) }
}
struct FindDuplicatesTool: Tool {
    let recorder: ActionRecorder
    let summary: String
    let name = "FindDuplicates"
    let description = "Report duplicate photo groups and open the review screen."
    func call(arguments: NoArguments) async throws -> String { _ = recorder.record(.showDuplicates); return summary }
}
struct FindLowQualityTool: Tool {
    let recorder: ActionRecorder
    let name = "FindLowQualityPhotos"
    let description = "Show photos that appear blurry."
    func call(arguments: NoArguments) async throws -> String { recorder.record(.showLowQuality) }
}
struct StorageStatisticsTool: Tool {
    let recorder: ActionRecorder
    let summary: String
    let name = "GetStorageStatistics"
    let description = "Get photo library storage statistics."
    func call(arguments: NoArguments) async throws -> String { _ = recorder.record(.showStorage); return summary }
}
struct CreateSmartAlbumTool: Tool {
    let recorder: ActionRecorder
    let name = "CreateSmartAlbum"
    let description = "Propose a new smart album. The user confirms it before it is saved."
    func call(arguments: AlbumArguments) async throws -> String { recorder.record(.proposeSmartAlbum(title: arguments.title, query: arguments.query)) }
}
struct GenerateMemoryTool: Tool {
    let recorder: ActionRecorder
    let name = "GenerateMemory"
    let description = "Propose a memory slideshow from matching photos. The user confirms it."
    func call(arguments: QueryArguments) async throws -> String { recorder.record(.proposeMemory(query: arguments.query)) }
}
struct FindByLocationTool: Tool {
    let recorder: ActionRecorder
    let name = "FindPhotosByLocation"
    let description = "Show photos taken in a named place."
    func call(arguments: QueryArguments) async throws -> String { recorder.record(.showSearch("photos taken in \(arguments.query.capitalized)")) }
}
struct FindByDateTool: Tool {
    let recorder: ActionRecorder
    let name = "FindPhotosByDate"
    let description = "Show photos from a time period such as 'last month', 'summer 2025' or '2024'."
    func call(arguments: QueryArguments) async throws -> String { recorder.record(.showSearch(arguments.query)) }
}

@MainActor
final class AssistantEngine {
    struct Reply: Sendable { var text: String; var actions: [AssistantAction]; var usedModel: Bool }
    private var session: LanguageModelSession?
    private let recorder = ActionRecorder()

    static var modelStatus: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): "This device doesn't support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence is turned off in Settings."
        case .unavailable(.modelNotReady): "The Apple Intelligence model is still downloading."
        case .unavailable: "Apple Intelligence isn't available right now."
        }
    }

    func respond(to input: String, duplicateSummary: String, storageSummary: String) async -> Reply {
        if Self.modelStatus == nil {
            let s = session ?? LanguageModelSession(tools: [
                SearchPhotosTool(recorder: recorder), FindDuplicatesTool(recorder: recorder, summary: duplicateSummary),
                FindLowQualityTool(recorder: recorder), StorageStatisticsTool(recorder: recorder, summary: storageSummary),
                CreateSmartAlbumTool(recorder: recorder), GenerateMemoryTool(recorder: recorder),
                FindByLocationTool(recorder: recorder), FindByDateTool(recorder: recorder),
            ], instructions: "You are Lumina AI, a concise assistant for the user's on-device photo library. Use a tool for every request about photos. Never state counts or facts a tool didn't return. You cannot delete photos; direct deletion requests to the Clean Up tab.")
            session = s
            do {
                let r = try await s.respond(to: input)
                return Reply(text: r.content, actions: recorder.drain(), usedModel: true)
            } catch {
                session = nil
                _ = recorder.drain()
            }
        }
        guard let action = CommandParser.validate(CommandParser.parse(input)) else {
            return Reply(text: "I didn't catch what to look for.", actions: [], usedModel: false)
        }
        let text: String = switch action {
        case .showSearch: "Here's what I can find."
        case .showDuplicates: duplicateSummary
        case .showLowQuality: "Here are photos that look blurry. Please check them yourself; the score is a heuristic."
        case .showStorage: storageSummary
        case .showLargestVideos: "Here are your videos, largest first."
        case .proposeSmartAlbum(let t, _): "I can create a smart album called “\(t)”. Confirm below."
        case .proposeMemory: "I can put together a memory from those photos. Confirm below."
        }
        return Reply(text: text, actions: [action], usedModel: false)
    }
}
