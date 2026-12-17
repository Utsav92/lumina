# Architecture

## Layers
| Folder | Contents | May depend on |
|---|---|---|
| `Domain/` | Value models, repository protocol, album rules, cleanup planner | Foundation |
| `AI/` | Classification, quality, hashing, duplicates, OCR, embeddings, search, assistant | Domain, system ML frameworks |
| `Data/` | PhotoKit and demo repositories, SwiftData store, vector store | Domain |
| `Services/` | Indexing coordinator, export, geocoding, background tasks, sync | Domain, Data, AI |
| `App/` | Composition root, router, `AppModel` | all of the above |
| `Features/`, `DesignSystem/` | SwiftUI views and screen view models | `AppModel`, Domain |

`DependencyContainer` is the only place concrete implementations are chosen.

## Concurrency
- `AppModel`, router and view models are `@MainActor`.
- `LibraryStore` is a `@ModelActor`; SwiftData objects never leave it. Callers get `Sendable` snapshots (`IndexedPhoto`, `PersonInfo`, …).
- `IndexingService`, `VectorStore`, `LocationService` and the Core ML wrappers are actors.
- Search and duplicate grouping run in detached tasks over value snapshots.

## Analysis pipeline
1. `AppModel.refresh()` joins PhotoKit assets with stored analysis.
2. `IndexingService.missing(for:)` computes the stages each asset still owes. An edited asset owes all of them.
3. Work runs in batches of 24 with 2–4 assets in flight (1 in Low Power Mode or at serious thermal state). It waits at critical thermal state, under critical memory pressure, or while paused.
4. Every stage fails independently. Only successful stages are marked complete.
5. After each batch: SwiftData save, vector flush, checkpoint. A killed app resumes from the persisted stage flags.

## Persistence
- SwiftData (`LuminaSchemaV1` + `LuminaMigrationPlan`) for structured metadata.
- Three `VectorStore` files for feature prints, CLIP embeddings and face embeddings (the last is AES-GCM sealed).
- OCR text is AES-GCM sealed inside SwiftData; the key lives in the Keychain, this-device-only.
- PhotoKit identifiers are device-local and are never synced.

## Search
`QueryParser` extracts hard filters (date, place, media type, favorites) and soft terms. `SearchEngine` scores category overlap, OCR/label matches and, if a CLIP model is installed, cosine similarity from `VectorStore`. Above 20k vectors, `VectorStore` prefilters with sign-bit Hamming distance before the exact rerank.

## Duplicate detection
- Exact: bucket by type/dimensions/duration, then stream SHA-256 only within buckets.
- Similar: multi-index hashing over 64-bit pHash (no all-pairs scan), dHash agreement, Vision feature-print distance veto.
- Moments: sliding time window plus burst ID, location and pHash.

## Deletion invariant
`AppModel.delete(ids:)` is the only route to `PHAssetChangeRequest.deleteAssets`. Every caller shows an app confirmation first, and PhotoKit shows its own. The assistant's action enum has no delete case.

## Project file
The `.xcodeproj` uses file-system-synchronized groups: new files in a folder are picked up automatically. `Scripts/generate_xcodeproj.py` regenerates it if targets change.
