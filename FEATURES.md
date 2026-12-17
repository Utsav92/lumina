# Features and how each was verified

✅ exercised by a test or a run · 🟡 implemented and compiles, not exercised end to end

| Feature | Status | Evidence |
|---|---|---|
| Onboarding (5 screens) | ✅ | UI test |
| iPhone tabs / iPad + Mac sidebar | ✅ | UI tests; iPad and Mac launched and screenshotted |
| PhotoKit read, analysis, deletion | ✅ | Live end-to-end test on simulator |
| Limited / denied / revoked access handling | ✅ | Integration tests with a mock repository |
| Grid, selection, filters, viewer open/close | ✅ | UI tests |
| Pinch zoom, drag selection, swipe to dismiss | 🟡 | Not scripted |
| Live Photos, video playback, RAW badges | 🟡 | No such assets in test libraries |
| Classification + user corrections | ✅ | Vision runs in tests; corrections survive reindex (test) |
| OCR search, encrypted text | ✅ | Unit, integration and UI tests |
| Query parsing and ranking | ✅ | Unit tests |
| CLIP semantic search | ✅ | Opt-in test with the real converted model |
| Exact / similar / burst duplicates | ✅ | Integration tests; exact also on real PhotoKit |
| Ignore group persists across rescans | ✅ | Integration test |
| Quality scoring, blur detection | ✅ | Unit tests (heuristic, uncalibrated on real photos) |
| Smart albums + rule builder | ✅ | Unit tests, UI test for creation |
| Memories: clustering, MP4 export | ✅ | Unit tests; export renders a playable file in a test |
| Memories: music track | 🟡 | |
| Memory titles via Foundation Models | 🟡 | Template fallback is tested |
| Lumina AI: command parser, validation | ✅ | Unit tests |
| Lumina AI: Foundation Models tool calling | 🟡 | |
| Face embedding model install + inference | ✅ | Opt-in test |
| Face grouping: merge, delete data | ✅ | Store tests with synthetic records |
| Face grouping accuracy on real people | 🟡 | Not evaluated |
| Places map, clustering, geocoding | 🟡 | |
| Cleanup totals without double counting | ✅ | Unit test |
| Deep links, per-section navigation state | ✅ | Unit + UI tests |
| App Intents / Shortcuts | 🟡 | Metadata builds; not invoked via Siri |
| Widgets (4) | 🟡 | Extension builds and embeds; not placed on a home screen |
| Camera: private capture store, relaunch, delete warning | ✅ | Unit tests; end-to-end on simulator with a stubbed camera |
| Camera: actual capture on hardware | 🟡 | The simulator has no camera |
| App Lock | 🟡 | Needs interactive authentication |
| Background processing task | 🟡 | System-scheduled |
| iCloud sync | 🟡 | Payload filtering is unit tested; never run against CloudKit |
