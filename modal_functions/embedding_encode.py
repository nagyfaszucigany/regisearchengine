import os
import json
from typing import Any, Dict, List

import numpy as np

from modal_functions.common import log, with_retry, RetryPolicy

try:
    import torch
    from transformers import AutoTokenizer, AutoModel
except Exception as e:
    torch = None
    AutoTokenizer = None
    AutoModel = None

MODEL_NAME = os.getenv("EMBED_MODEL", "intfloat/e5-large-v2")  # 1024-dim

class Encoder:
    def __init__(self) -> None:
        if torch is None:
            raise RuntimeError("transformers+torch not available")
        self.tokenizer = AutoTokenizer.from_pretrained(MODEL_NAME)
        self.model = AutoModel.from_pretrained(MODEL_NAME)
        self.model.eval()
        if torch.cuda.is_available():
            self.model = self.model.cuda()

    def encode(self, text: str) -> List[float]:
        device = "cuda" if torch.cuda.is_available() else "cpu"
        tok = self.tokenizer(text, max_length=512, truncation=True, padding=True, return_tensors="pt")
        tok = {k: v.to(device) for k, v in tok.items()}
        with torch.no_grad():
            out = self.model(**tok)
            # mean pooling
            last = out.last_hidden_state
            mask = tok["attention_mask"].unsqueeze(-1)
            pooled = (last * mask).sum(dim=1) / mask.sum(dim=1).clamp(min=1)
            # L2 norm
            pooled = torch.nn.functional.normalize(pooled, p=2, dim=1)
        vec = pooled[0].detach().cpu().float().numpy()
        if vec.shape[0] != 1024:
            raise RuntimeError(f"expected 1024-dim, got {vec.shape[0]}")
        return vec.tolist()

_encoder: Encoder | None = None

def get_encoder() -> Encoder:
    global _encoder
    if _encoder is None:
        log("info", "encoder_init", model=MODEL_NAME)
        _encoder = Encoder()
    return _encoder

def handle_encode(req: Dict[str, Any]) -> Dict[str, Any]:
    text = req.get("text", "")
    if not isinstance(text, str) or not text.strip():
        return {"error": "empty_text"}

    policy = RetryPolicy(max_retries=int(os.getenv("MODAL_MAX_RETRIES", "4")))
    def run() -> Dict[str, Any]:
        enc = get_encoder()
        emb = enc.encode(text)
        return {"embedding": emb}

    res = with_retry(run, policy, "encode", classify=lambda e: True)
    return res

# Modal entrypoint
try:
    import modal
    app = modal.App("neural-search-embedding-encode")

    image = (
        modal.Image.debian_slim(python_version="3.11")
        .pip_install("torch", "transformers", "numpy")
    )

    @app.function(image=image, gpu="A100", timeout=600)
    def encode(text: str) -> Dict[str, Any]:
        return handle_encode({"text": text})
except Exception:
    app = None
