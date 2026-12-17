# Models

## Built in (nothing to install)
Vision: `ClassifyImageRequest`, `RecognizeTextRequest`, `GenerateImageFeaturePrintRequest`, `CalculateImageAestheticsScoresRequest`, face detection/landmarks/capture quality. Foundation Models is used for memory titles and the assistant when `SystemLanguageModel` reports available; otherwise templates and a command parser are used.

Vision feature prints are image-to-image only. They are used for duplicate detection and never for text search.

## Optional: CLIP visual search
- Model: [openai/clip-vit-base-patch32](https://huggingface.co/openai/clip-vit-base-patch32), **MIT License**. About 290 MB converted (FP16).
- Convert (about 5 minutes including downloads):
  ```sh
  uv run --python 3.11 --with 'torch==2.5.1' --with 'transformers==4.44.2' --with 'coremltools==8.3.0' \
         --with 'numpy<2' Scripts/convert_clip.py LocalModels/CLIP
  ```
- Install: **Settings → Model information → Image-text search → Install…**, choose the `CLIP` folder.
- Contract:

  | File | Input | Output |
  |---|---|---|
  | `ImageEncoder.mlpackage` | `image`: 224×224 RGB, aspect-fill center crop, /255 in the model input, CLIP mean/std inside the graph | `embedding`: Float32 [1, 512] |
  | `TextEncoder.mlpackage` | `tokens`: Int32 [1, 77], CLIP BPE with BOS 49406 / EOS 49407 | `embedding`: Float32 [1, 512] |
  | `vocab.json`, `merges.txt` | tokenizer files | |

  Both encoders must carry the same `lumina.family` metadata value or Lumina refuses to load them.
- Matching: a photo counts as a visual match at cosine >= 0.23 and within 0.045 of the best match (`SearchEngine.semanticFloor` / `semanticMargin`). Calibrated on a small set (18 photos, 14 queries); re-measure if you change the model.
- Verified: conversion run on macOS 27; tokenizer output matches OpenAI's IDs; install + text-to-image retrieval passes `CLIPModelTests` on the iOS 27.3 simulator.

## Optional: face embeddings (for grouping by person)
- Model: [OpenCV Zoo SFace](https://github.com/opencv/opencv_zoo/tree/main/models/face_recognition_sface), **Apache-2.0**. About 38 MB.
- Convert:
  ```sh
  uv run --python 3.11 --with 'torch==2.5.1' --with 'coremltools==8.3.0' --with 'numpy<2' --with 'onnx==1.16.2' \
         --with onnx2torch --with onnxruntime --with pillow Scripts/convert_sface.py LocalModels
  ```
- Install: **Settings → Model information → Face embeddings → Install…**, choose `FaceEmbedder.mlpackage`, then enable Face grouping.
- Contract: `image` 112×112 RGB (0–255) → `embedding` Float32 [1, 128].
- Verified: Core ML output matches ONNX Runtime (cosine 1.000000); installs and embeds in `FaceModelTests`. **Grouping accuracy on real faces has not been evaluated.** Lumina aligns crops by eye angle only, not the 5-point alignment SFace was trained with, and the clustering threshold (0.45) is untuned.

## Optional: custom classifier
Any Core ML image classifier that Vision can run (image in, class labels + probabilities out). Map its labels to categories in `AI/Classification/CategoryMapper.swift`. Not tested with a specific model.

## Licensing
No model weights are part of the source. `LocalModels/` holds locally converted copies and is git-ignored. You are responsible for the license of any other model you install, and for the legal requirements around biometric processing where you distribute the app.
