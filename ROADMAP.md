# Roadmap

1. Validate on a physical iPhone with a real, large library; profile with Instruments.
2. Cache category counts and album memberships off the main actor (removes the main scaling risk in Home/Discover).
3. Memory-map `VectorStore` and append incrementally.
4. Calibrate the blur threshold on labelled photos; use subject-region sharpness so bokeh and skies aren't flagged.
5. Five-point face alignment for SFace and threshold tuning on a consented test set.
6. Back off permanently failing assets instead of retrying them on every scan.
7. Run CloudKit sync against a real container; add deletion tombstones for albums.
8. Localize UI and query parsing.
9. macOS widget target.
10. Video-specific analysis (multiple keyframes rather than the poster frame).
