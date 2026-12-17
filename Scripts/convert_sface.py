#!/usr/bin/env python3
"""Convert OpenCV Zoo SFace (Apache-2.0) to the face embedding model Lumina can install.

  uv run --python 3.11 --with 'torch==2.5.1' --with 'coremltools==8.3.0' --with 'numpy<2' \
         --with 'onnx==1.16.2' --with onnx2torch --with onnxruntime Scripts/convert_sface.py ~/LuminaModels

Output: FaceEmbedder.mlpackage   in: image 112x112 RGB   out: embedding [1, 128]
Verifies the Core ML output against ONNX Runtime before finishing.
"""
import shutil, sys, urllib.request
from pathlib import Path
import coremltools as ct, numpy as np, onnx, onnxruntime, torch
from onnx2torch import convert
from PIL import Image

URL = "https://github.com/opencv/opencv_zoo/raw/main/models/face_recognition_sface/face_recognition_sface_2021dec.onnx"
out = Path(sys.argv[1]).expanduser(); out.mkdir(parents=True, exist_ok=True)
src = out / "sface.onnx"
if not src.exists():
    urllib.request.urlretrieve(URL, src)
model = onnx.load(str(src))
net = convert(model).eval()
with torch.no_grad():
    traced = torch.jit.trace(net, torch.rand(1, 3, 112, 112) * 255)
ml = ct.convert(traced, inputs=[ct.ImageType(name="image", shape=(1, 3, 112, 112), color_layout=ct.colorlayout.RGB)],
                outputs=[ct.TensorType(name="embedding", dtype=np.float32)],
                minimum_deployment_target=ct.target.iOS18, compute_precision=ct.precision.FLOAT32)
ml.license = "Apache-2.0 (OpenCV Zoo SFace)"
dest = out / "FaceEmbedder.mlpackage"
if dest.exists(): shutil.rmtree(dest)
ml.save(str(dest))

rng = np.random.default_rng(7)
px = rng.integers(0, 256, (112, 112, 3), dtype=np.uint8)
sess = onnxruntime.InferenceSession(str(src))
ref = sess.run(None, {sess.get_inputs()[0].name: px.transpose(2, 0, 1)[None].astype(np.float32)})[0].ravel()
got = ct.models.MLModel(str(dest), compute_units=ct.ComputeUnit.CPU_ONLY).predict({"image": Image.fromarray(px)})["embedding"].ravel()
cos = float(ref @ got / (np.linalg.norm(ref) * np.linalg.norm(got)))
print(f"cosine similarity vs ONNX Runtime: {cos:.6f}  dims={got.size}")
if cos < 0.999:
    sys.exit("conversion does not match the reference model")
print("wrote", dest)
