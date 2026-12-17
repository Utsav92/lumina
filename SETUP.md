# Setup

## Simulator or Mac
Open `Lumina.xcodeproj`, pick the `Lumina` scheme and a destination, press ⌘R. The Mac build is ad-hoc signed ("Sign to Run Locally").

## Demo configuration
Launch argument `-LuminaDemo` replaces PhotoKit with 32 procedurally drawn images (including planted duplicates, a burst, a blurred frame, a receipt and a screenshot). Demo mode uses an in-memory database and a separate defaults suite. Add `-LuminaOnboarding` to see onboarding.

## Physical device
1. Set your Development Team on the `Lumina` and `LuminaWidgets` targets.
2. Change `app.lumina.photos` and `app.lumina.photos.widgets` to bundle IDs you own.
3. Change the App Group `group.app.lumina.photos` in both `.entitlements` files and in `Shared/WidgetSnapshot.swift`.
4. Change the background task identifier in `Config/Lumina-Info.plist` and `BackgroundTaskService.swift` if you renamed the app ID.

## Permissions already configured
`NSPhotoLibraryUsageDescription`, `NSPhotoLibraryAddUsageDescription`, `NSFaceIDUsageDescription`, BGTask identifier, `lumina://` URL scheme, macOS sandbox with Photos access, `PrivacyInfo.xcprivacy`.

## Optional: iCloud sync
Off and hidden by default. To try it: add the iCloud (CloudKit) capability with a container, and add `LuminaCloudKitContainer` = `<your container id>` to `Config/Lumina-Info.plist`. This path has not been run against a real container.

## Deep links
`lumina://home`, `library`, `discover`, `cleanup`, `settings`, `duplicates`, `favorites`, `memories`, `analyze`, `search?q=beach`, `category/dogs`, `album/<uuid>`
