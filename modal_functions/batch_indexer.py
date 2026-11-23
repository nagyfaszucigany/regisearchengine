import os
import json
import hashlib
from typing import Any, Dict, List, Tuple

import numpy as np

from modal_functions.common import log, with_retry, RetryPolicy
from modal_functions.embedding_encode import handle_encode

INDEX_DIR = os.getenv("INDEX_DIR", "data/index")
VEC_PATH = os.path.join(INDEX_DIR, "vectors.npy")
META_PATH = os.path.join(INDEX_DIR, "meta.jsonl")

def _ensure_dir() -> None:
    os.makedirs(INDEX_DIR, exist_ok=True)

def _load() -> Tuple[np.ndarray, List[Dict[str, Any]]]:
    if not os.path.exists(VEC_PATH) or not os.path.exists(META_PATH):
        return np.zeros((0, 1024), dtype=np.float32), []
    vecs = np.load(VEC_PATH).astype(np.float32)
    meta: List[Dict[str, Any]] = []
    with open(META_PATH, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                meta.append(json.loads(line))
    return vecs, meta

def _save(vecs: np.ndarray, meta: List[Dict[str, Any]]) -> None:
    _ensure_dir()
    np.save(VEC_PATH, vecs.astype(np.float32))
    with open(META_PATH, "w", encoding="utf-8") as f:
        for m in meta:
            f.write(json.dumps(m, ensure_ascii=False) + "\n")

def index_documents(docs: List[Dict[str, Any]]) -> Dict[str, Any]:
    policy = RetryPolicy(max_retries=int(os.getenv("MODAL_MAX_RETRIES", "4")))

    def run() -> Dict[str, Any]:
        vecs, meta = _load()
        existing = {int(m["id"]) for m in meta if "id" in m}
        new_vecs: List[np.ndarray] = []
        new_meta: List[Dict[str, Any]] = []

        for d in docs:
            doc_id = int(d["id"])
            if doc_id in existing:
                continue
            text = str(d.get("text", ""))[:8000]
            title = str(d.get("title", ""))[:500]
            url = str(d.get("url", ""))[:2000]
            emb = handle_encode({"text": text}).get("embedding")
            if not isinstance(emb, list) or len(emb) != 1024:
                raise RuntimeError("encode_failed")
            v = np.asarray(emb, dtype=np.float32)
            new_vecs.append(v)
            new_meta.append({"id": doc_id, "title": title, "url": url, "text": text})

        if new_vecs:
            mat = np.vstack(new_vecs).astype(np.float32)
            mat = mat / (np.linalg.norm(mat, axis=1, keepdims=True) + 1e-12)
            vecs = np.vstack([vecs, mat]) if vecs.shape[0] else mat
            meta.extend(new_meta)
            _save(vecs, meta)

        return {"indexed": len(new_meta), "total": len(meta)}

    return with_retry(run, policy, "batch_index", classify=lambda e: True)

try:
    import modal
    app = modal.App("neural-search-batch-indexer")
    image = modal.Image.debian_slim(python_version="3.11").pip_install("numpy", "torch", "transformers")
    vol = modal.Volume.from_name("neural-search-index", create_if_missing=True)

    @app.function(image=image, volumes={"/index": vol}, schedule=modal.Cron("0 2 * * *"), timeout=3600)
    def run_indexer() -> Dict[str, Any]:
        os.environ["INDEX_DIR"] = "/index"
        # In production, fetch new docs from Postgres/S3 here.
        # For safety, this function requires an explicit DOC_SOURCE_JSON env.
        src = os.getenv("DOC_SOURCE_JSON", "[]")
        docs = json.loads(src)
        return index_documents(docs)
except Exception:
    app = None
