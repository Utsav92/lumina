# Privacy

## What Lumina stores
| Data | Where | Protection | Synced? | Erase with |
|---|---|---|---|---|
| PhotoKit identifiers, dates, dimensions, GPS from the asset | SwiftData, app container | OS file protection | No | Delete all AI metadata |
| Categories, quality scores, image hashes | SwiftData | OS file protection | No | Delete all AI metadata |
| Feature prints, CLIP embeddings | Vector files, app container | OS file protection | No | Delete all AI metadata |
| Recognized text | SwiftData | AES-GCM, Keychain key | No | Delete recognized text |
| Face boxes, names (opt-in) | SwiftData | OS file protection | No | Delete face data |
| Face embeddings (opt-in) | Vector file | AES-GCM, Keychain key | No | Delete face data |
| Smart album rules | SwiftData | OS file protection | Only if sync is configured and on; rules using people or OCR text are excluded | Reset Lumina |
| Search history | UserDefaults | OS | No | Clear search history |
| Place-name cache (opt-in) | App container | OS | No | Delete all AI metadata |
| Widget previews (small JPEGs) | App Group | OS file protection; removed from the snapshot while App Lock is on | No | Reset Lumina |

| Photos taken with Lumina's camera | Full files in the app container (`Application Support/Lumina/Captures`); not added to the Photos app. Included in device backups. **Deleting the app deletes them.** | OS file protection | No | Deleting the photo in Lumina (permanent). Not touched by Reset Lumina |

Photos from your system library are never copied into Lumina. Sharing writes a temporary copy, removed by *Clear cache*.

## Network
No analytics, no accounts, no third-party SDKs, no external AI services. Traffic can go to Apple in these cases:
- Viewing, sharing or exporting an item that is only in iCloud downloads it from iCloud Photos.
- Background analysis of iCloud-only originals: **off by default**, Wi-Fi-only by default.
- Place names: photo coordinates go to Apple's geocoder, **off until you tap "Look up place names"**.
- Map tiles, when you open a map.
- CloudKit sync, only in builds configured for it and only when switched on.

## Logging
Recognized text, file names and coordinates are not logged.

## App Lock
Uses `LocalAuthentication` (biometrics or passcode), re-locks on background, hides widget images, and hides smart album names from Shortcuts. It is a UI gate; it does not add a second layer of encryption to the database.
