# Performance

## Measured
Release build, macOS 27, Apple silicon Mac (15 cores, 24 GB), XCTest clock metric, synthetic in-memory data.

| Operation, 100,000 items | Time |
|---|---|
| Keyword/category search, full ranking | 10 ms |
| Smart album rule (category AND quality) | 10 ms |
| Near-duplicate candidate generation (random 64-bit hashes, distance ≤ 6) | 41 ms (1 run) |
| Vector search, 512-d, top 100, Hamming prefilter + exact rerank | ~1.1 ms |

These measure Lumina's algorithms only. They exclude PhotoKit I/O, image decoding, Vision/Core ML inference, and UI. Real hashes cluster more than random ones, so candidate generation on a real library will be slower.

## Targets, not yet measured
Scrolling frame rate on a 100k library, first full-analysis duration, battery use, memory high-water mark. These need Instruments on a physical device.

## What the code does about it
- Lazy grids paged 600 items at a time; thumbnails cancelled on disappear; `PHCachingImageManager` preheating; 160 MB `NSCache`.
- Analysis uses 640 px images (1600 px only when OCR or faces are needed), 2–4 in flight.
- Search is debounced 250 ms and runs off the main actor.
- OSLog signposts: `analysis-batch`, `search` (Points of Interest in Instruments).

## Known scaling costs
- The whole metadata index is held in memory and rebuilt on refresh.
- Home, Discover and Albums compute counts in view bodies on the main actor. Fine at thousands of items; expect hitches toward 100k. First item on the roadmap.
- `VectorStore` rewrites its file on flush and keeps vectors in RAM (512-d × 100k ≈ 200 MB).
- DBSCAN for faces is O(n²).

## Quality score
`score = 100 × Σ(wᵢ·mᵢ) / Σwᵢ` with sharpness .30 (log Laplacian variance), exposure .20 (distance from mid luma, minus clipping), resolution .15 (megapixels / 12), aesthetics .20 (Vision, mapped to 0–1), noise .15 (Immerkær estimator). If aesthetics is unavailable its weight drops out. "Blurry" means normalized sharpness < 0.25.
