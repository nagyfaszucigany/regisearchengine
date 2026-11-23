import os
import json
from typing import Any, Dict, List, Tuple

import numpy as np

from modal_functions.common import log, with_retry, RetryPolicy

INDEX_DIR = os.getenv("INDEX_DIR", "data/index")
VEC_PATH = os.path.join(INDEX_DIR, "vectors.npy")
META_PATH = os.path.join(INDEX_DIR, "meta.jsonl")

def _load_index() -> Tuple[np.ndarray, List[Dict[str, Any]]]:
    if not os.path.exists(VEC_PATH) or not os.path.exists(META_PATH):
        return np.zeros((0, 1024), dtype=np.float32), []
    vecs = np.load(VEC_PATH)
    meta: List[Dict[str, Any]] = []
    with open(META_PATH, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            meta.append(json.loads(line))
    if vecs.shape[0] != len(meta):
        raise RuntimeError("index_meta_mismatch")
    return vecs.astype(np.float32), meta

_vecs: np.ndarray | None = None
_meta: List[Dict[str, Any]] | None = None

def _ensure_loaded() -> Tuple[np.ndarray, List[Dict[str, Any]]]:
    global _vecs, _meta
    if _vecs is None or _meta is None:
        log("info", "index_load", path=INDEX_DIR)
        _vecs, _meta = _load_index()
    return _vecs, _meta

def _topk(scores: np.ndarray, k: int) -> np.ndarray:
    k = max(0, min(k, scores.shape[0]))
    if k == 0:
        return np.zeros((0,), dtype=np.int64)
    # partial selection without full sort
    idx = np.argpartition(-scores, kth=k-1)[:k]
    # order the selected k
    return idx[np.argsort(-scores[idx])]

def handle_search(req: Dict[str, Any]) -> Dict[str, Any]:
    emb = req.get("embedding")
    k = int(req.get("k", 10))
    if isinstance(emb, str):
        try:
            emb = json.loads(emb)
        except Exception:
            return {"error": "bad_embedding"}
    if not isinstance(emb, list) or len(emb) != 1024:
        return {"error": "bad_embedding_dim"}

    q = np.asarray(emb, dtype=np.float32)
    q = q / (np.linalg.norm(q) + 1e-12)

    vecs, meta = _ensure_loaded()
    if vecs.shape[0] == 0:
        return {"results": []}

    # cosine similarity
    scores = vecs @ q
    idx = _topk(scores, k)

    out: List[Dict[str, Any]] = []
    for j in idx.tolist():
        m = meta[j]
        out.append({
            "id": int(m["id"]),
            "score": float(scores[j]),
            "title": m.get("title", ""),
            "url": m.get("url", ""),
            "text": m.get("text", ""),
        })
    return {"results": out}

try:
    import modal
    app = modal.App("neural-search-vector-search")

    image = modal.Image.debian_slim(python_version="3.11").pip_install("numpy")
    vol = modal.Volume.from_name("neural-search-index", create_if_missing=True)

    @app.function(image=image, gpu="A100", volumes={"/index": vol}, timeout=600)
    def search(embedding: List[float], k: int = 10) -> Dict[str, Any]:
        os.environ["INDEX_DIR"] = "/index"
        return handle_search({"embedding": embedding, "k": k})
except Exception:
    app = None
