import os
import json
import subprocess
from typing import Any, Dict, List

from modal_functions.common import log, with_retry, RetryPolicy

BEND_BIN_DIR = os.getenv("BEND_BIN_DIR", "build/bend")

def handle_graph(req: Dict[str, Any]) -> Dict[str, Any]:
    nodes = req.get("nodes")
    if isinstance(nodes, str):
        try:
            nodes = json.loads(nodes)
        except Exception:
            return {"error": "bad_nodes"}
    if not isinstance(nodes, list):
        return {"error": "bad_nodes"}

    # Run pagerank as baseline graph compute
    pagerank_bin = os.path.join(BEND_BIN_DIR, "pagerank")
    if not os.path.exists(pagerank_bin):
        return {"error": "pagerank_bin_missing"}

    inp = json.dumps({"nodes": nodes}, ensure_ascii=False)
    policy = RetryPolicy(max_retries=int(os.getenv("MODAL_MAX_RETRIES", "4")))

    def run() -> Dict[str, Any]:
        p = subprocess.run([pagerank_bin, "--json"], input=inp.encode("utf-8"), stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
        if p.returncode != 0:
            raise RuntimeError(p.stderr.decode("utf-8", "ignore")[:2000])
        return json.loads(p.stdout.decode("utf-8"))

    return with_retry(run, policy, "graph_compute", classify=lambda e: True)

try:
    import modal
    app = modal.App("neural-search-graph-compute")
    image = modal.Image.debian_slim(python_version="3.11").pip_install()
    vol = modal.Volume.from_name("neural-search-graph", create_if_missing=True)

    @app.function(image=image, gpu="A100", volumes={"/graph": vol}, timeout=600)
    def graph(nodes: List[str]) -> Dict[str, Any]:
        os.environ["BEND_BIN_DIR"] = "/graph"
        return handle_graph({"nodes": nodes})
except Exception:
    app = None
