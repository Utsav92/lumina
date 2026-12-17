# Testing

## Results (17 Dec 2026, Xcode 27.3, macOS 27.0)
| Suite | Where | Result |
|---|---|---|
| Unit + integration (Swift Testing) | macOS 27, Debug | 99 pass, including opt-in suites skipped by default |
| CLIP model tests | iOS 27.3 simulator, opt-in | 2 pass |
| Face model test | iOS 27.3 simulator, opt-in | 1 pass |
| UI tests (XCUITest) | iPhone 18 Pro simulator, iOS 27.3 | 12 pass |
| Live PhotoKit end-to-end | disposable iPhone 17 simulator, opt-in | 1 pass |
| Performance (XCTest) | macOS 27, Release | 4 pass, numbers in PERFORMANCE.md |

## Commands
```sh
# Unit + integration
xcodebuild -scheme Lumina -destination 'platform=macOS' test -skip-testing:LuminaTests/PerformanceTests

# UI
xcodebuild -scheme LuminaUITests -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -parallel-testing-enabled NO test

# Performance (Release)
xcodebuild -scheme Lumina -configuration Release ENABLE_TESTABILITY=YES LUMINA_HARDENED=NO \
  -destination 'platform=macOS' test -only-testing:LuminaTests/PerformanceTests

# Models (after converting, see MODELS.md)
TEST_RUNNER_LUMINA_CLIP_DIR=$PWD/LocalModels/CLIP \
TEST_RUNNER_LUMINA_FACE_MODEL=$PWD/LocalModels/FaceEmbedder.mlpackage \
xcodebuild -scheme Lumina -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -parallel-testing-enabled NO test \
  -only-testing:LuminaTests/CLIPModelTests -only-testing:LuminaTests/FaceModelTests
```

## Live PhotoKit test
`PhotoKitLiveTests` **deletes a photo**. Run it only on a throwaway simulator:
```sh
ID=$(xcrun simctl create Lumina-Test "iPhone 17")
xcrun simctl boot $ID
xcrun simctl addmedia $ID some1.jpg some2.jpg copy-of-some1.jpg   # include one byte-identical copy
xcrun simctl privacy $ID grant photos app.lumina.photos           # after the app has been installed once
TEST_RUNNER_LUMINA_LIVE_PHOTOKIT=1 xcodebuild -scheme LuminaUITests -destination "platform=iOS Simulator,id=$ID" \
  -parallel-testing-enabled NO -only-testing:LuminaUITests/PhotoKitLiveTests test
xcrun simctl delete $ID
```

## Not covered by automated tests
Foundation Models responses, widgets on a home screen, Siri invocation, BGProcessingTask firing, Face ID, CloudKit, Live Photos, videos, RAW files, music muxing in exports, real-face clustering, anything on physical hardware.
