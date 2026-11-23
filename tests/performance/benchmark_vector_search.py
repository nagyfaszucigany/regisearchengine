import argparse
import json
import time
import numpy as np
from modal_functions.vector_search import handle_search
from modal_functions.batch_indexer import index_documents

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n", type=int, default=2000)
    args = ap.parse_args()

    docs = [{"id": i, "title": f"doc{i}", "url": "", "text": f"document {i} about neural search"} for i in range(args.n)]
    index_documents(docs)

    q = np.random.randn(1024).astype(np.float32)
    q = q / (np.linalg.norm(q) + 1e-12)

    t0 = time.time()
    for _ in range(50):
        handle_search({"embedding": q.tolist(), "k": 10})
    dt = time.time() - t0
    print(json.dumps({"iters": 50, "secs": dt, "qps": 50/dt}))

if __name__ == "__main__":
    main()
