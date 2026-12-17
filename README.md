# Lumina

**[▶ Watch the demo (2:11)](Documentation/Demo/Lumina_Demo_v3.mp4)**

Recorded in the iOS simulator, with recognition, transcription and subject-mask results precomputed on a Mac.

A privacy-first photo organizer for iPhone, iPad and Mac. Categorizes and searches your library, finds duplicates, and helps you clean up, with all analysis running on the device.

| Onboarding | Library | Search by text in a photo | Duplicates | Review before deleting |
|---|---|---|---|---|
| ![](Documentation/Screenshots/01-onboarding.png) | ![](Documentation/Screenshots/03-library.png) | ![](Documentation/Screenshots/04-search.png) | ![](Documentation/Screenshots/07-duplicates.png) | ![](Documentation/Screenshots/08-review.png) |

## Features
- On-device classification (Vision) into 21 categories, with user corrections
- Search by category, text in photos (OCR), date, place, favorites; visual search with an optional CLIP model
- Exact (SHA-256), visually similar, and burst/moment duplicate detection
- Blur and technical-quality scoring
- Smart albums with an AND/OR/exclude rule builder
- Memories with slideshow and MP4 export
- Photo map, place albums, travel timeline
- Optional, opt-in face detection and grouping
- Lumina AI assistant (Apple Foundation Models, with a deterministic fallback)
- Built-in camera (iPhone/iPad): photos you take are saved privately inside Lumina, not to the Photos app
- Widgets, App Intents and Shortcuts, App Lock

Details and verification status for each: [FEATURES.md](FEATURES.md).

## Technology
Swift 6 (strict concurrency), SwiftUI, Observation, SwiftData, PhotoKit, Vision, Core ML, Accelerate, FoundationModels, MapKit, AVFoundation, WidgetKit, App Intents. No third-party dependencies.

## Architecture
```
SwiftUI views  →  view models / AppModel (@MainActor)
                        │
                 use cases (Domain)
                        │
        PhotoLibraryRepository (protocol)
          ├── PhotoKitRepository        production
          └── DemoPhotoRepository       -LuminaDemo, tests
                        │
  IndexingService (actor) ── Vision · Core Image · Core ML
                        │
        LibraryStore (@ModelActor, SwiftData) + VectorStore (actor)
                        │
              search · duplicates · smart albums
```
More in [ARCHITECTURE.md](ARCHITECTURE.md).

## Requirements
Xcode 26+, iOS/iPadOS/macOS 26+. Developed and tested with Xcode 27.3.

## Install and run
```sh
open Lumina.xcodeproj
```
Select the **Lumina** scheme and press ⌘R. To try it without your photos, enable the `-LuminaDemo` argument in *Edit Scheme → Run → Arguments*.

For a physical device or the widgets on device, choose your team and change the bundle IDs and App Group. See [SETUP.md](SETUP.md).

## Build and test from the command line
```sh
xcodebuild -scheme Lumina -destination 'platform=macOS' build
xcodebuild -scheme Lumina -destination 'platform=macOS' test -skip-testing:LuminaTests/PerformanceTests
xcodebuild -scheme LuminaUITests -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -parallel-testing-enabled NO test
```
See [TESTING.md](TESTING.md).

## Models
Nothing to download for the core app. Visual search and face grouping by person each need an optional Core ML model; verified conversion scripts are included. See [MODELS.md](MODELS.md).

## Permissions
Photos (read/write; deletion always needs your confirmation plus the system's), Camera only when you tap the camera button. Face ID only if you enable App Lock. No live location. See [PRIVACY.md](PRIVACY.md).

## Known limitations
- Tested in simulators and on macOS 27. **Not yet run on a physical iPhone or iPad.**
- iCloud sync is implemented but disabled by default and has never been run against a real container.
- Blur detection is a heuristic and flags some smooth, low-texture images.
- English-only query parsing and UI.
- Full list: [PROGRESS.md](PROGRESS.md#known-issues). Planned work: [ROADMAP.md](ROADMAP.md).
