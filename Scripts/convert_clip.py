#!/usr/bin/env python3
"""Convert OpenAI CLIP ViT-B/32 (MIT license) into the model folder Lumina's Settings can install.

  uv run --python 3.11 --with 'torch==2.5.1' --with 'transformers==4.44.2' --with 'coremltools==8.3.0' \
         --with 'numpy<2' Scripts/convert_clip.py ~/LuminaModels/CLIP

Output: ImageEncoder.mlpackage, TextEncoder.mlpackage, vocab.json, merges.txt
  ImageEncoder  in: image   224x224 RGB image      out: embedding [1, 512]
  TextEncoder   in: tokens  int32 [1, 77]          out: embedding [1, 512]
"""
import shutil, sys
from pathlib import Path
import coremltools as ct, numpy as np, torch
from huggingface_hub import hf_hub_download
from transformers import CLIPModel

REPO = "openai/clip-vit-base-patch32"
FAMILY = "openai-clip-vit-b32"
out = Path(sys.argv[1]).expanduser(); out.mkdir(parents=True, exist_ok=True)
clip = CLIPModel.from_pretrained(REPO, attn_implementation="eager").eval()

class ImageEncoder(torch.nn.Module):
    def __init__(self):
        super().__init__(); self.m = clip
        self.register_buffer("mean", torch.tensor([0.48145466, 0.4578275, 0.40821073]).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor([0.26862954, 0.26130258, 0.27577711]).view(1, 3, 1, 1))
    def forward(self, x):  # x arrives in 0...1
        pooled = self.m.vision_model(pixel_values=(x - self.mean) / self.std)[1]
        return self.m.visual_projection(pooled)

class TextEncoder(torch.nn.Module):
    def __init__(self):
        super().__init__(); self.t = clip.text_model; self.p = clip.text_projection
    def forward(self, ids):
        e = self.t.embeddings(input_ids=ids)
        mask = torch.full((1, 1, 77, 77), -1e4).triu(1)
        h = self.t.encoder(inputs_embeds=e, causal_attention_mask=mask)[0]
        h = self.t.final_layer_norm(h)
        eot = (ids == 49407).int().argmax(dim=-1)  # first end-of-text token
        return self.p(h[0].index_select(0, eot))

def save(module, example, inputs, name):
    with torch.no_grad():
        traced = torch.jit.trace(module.eval(), example, check_trace=False)
    ml = ct.convert(traced, inputs=inputs, outputs=[ct.TensorType(name="embedding", dtype=np.float32)],
                    minimum_deployment_target=ct.target.iOS18, compute_precision=ct.precision.FLOAT16)
    ml.user_defined_metadata["lumina.family"] = FAMILY
    ml.license = "MIT (OpenAI CLIP)"
    dest = out / f"{name}.mlpackage"
    if dest.exists(): shutil.rmtree(dest)
    ml.save(str(dest)); print("wrote", dest)

save(ImageEncoder(), torch.rand(1, 3, 224, 224),
     [ct.ImageType(name="image", shape=(1, 3, 224, 224), scale=1 / 255.0, color_layout=ct.colorlayout.RGB)], "ImageEncoder")
ids = torch.full((1, 77), 49407, dtype=torch.int32); ids[0, 0] = 49406; ids[0, 1] = 1929
save(TextEncoder(), ids, [ct.TensorType(name="tokens", shape=(1, 77), dtype=np.int32)], "TextEncoder")
for f in ["vocab.json", "merges.txt"]:
    shutil.copy(hf_hub_download(REPO, f), out / f)
print("done")
