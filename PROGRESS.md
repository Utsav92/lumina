# Progress

## Current phase
All 8 phases implemented. Remaining work is validation that needs hardware, an Apple Developer account, or real-world data.

## Completed
- [x] 1 Foundation: project (app, widgets, unit, UI targets), DI, SwiftData, design system, navigation, onboarding
- [x] 2 Photo management: PhotoKit, permissions, grid, caching, viewer, selection, sharing
- [x] 3 AI analysis: incremental pipeline, classification, OCR, quality, checkpoints
- [x] 4 Duplicates: exact, perceptual, moments, review, confirmed deletion
- [x] 5 Search: parser, filters, vector store, CLIP integration, ranking
- [x] 6 Advanced: faces (opt-in), smart albums, memories + export, map, assistant
- [x] 7 Ecosystem: widgets, App Intents/Shortcuts, iPad and macOS layouts
- [x] 8 Readiness: tests, performance tests, accessibility audit on two screens, docs, Release build

## Build status
- iOS 27.3 simulator: Debug ✅, Release ✅
- macOS 27: Debug ✅ (ad-hoc signed)
- Physical device / App Store archive: not attempted (no signing identity on this machine)

## Test results
99 unit/integration tests (opt-in model tests skip by default) and 12 UI tests passing. The opt-in model and live PhotoKit tests were last run before the camera and search-cutoff changes. See TESTING.md.

## Bugs found by testing and fixed
- Crash on dealloc of `IndexingService` if analysis never ran (inactive dispatch source)
- Analysis didn't start when photo access was granted from inside the app (found by the live PhotoKit run)
- Assistant album titles lost the word "my"
- Visual search returned nearly every photo: any CLIP similarity above 0.17 counted as a match

## Known issues
- Not run on physical hardware.
- Blur detection flags some smooth, low-texture images. Threshold is uncalibrated.
- Face grouping accuracy is unevaluated (see MODELS.md).
- Home/Discover compute counts on the main actor; expect hitches on very large libraries.
- Assets that permanently fail a stage are retried on each scan.
- Location search only matches photos whose place names have been looked up (opt-in).
- Hidden assets are never indexed.
- Sync merges album additions only; deletions don't propagate.
- English only.

## External model requirements
None for the core app. Optional: CLIP ViT-B/32 (MIT), SFace (Apache-2.0). See MODELS.md.
