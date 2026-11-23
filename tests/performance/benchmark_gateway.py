import argparse
import json
import time
import requests

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", default="http://127.0.0.1:8080/search")
    ap.add_argument("--quick", action="store_true")
    args = ap.parse_args()

    iters = 5 if args.quick else 50
    t0 = time.time()
    for _ in range(iters):
        r = requests.post(args.url, json={"query": "Explain cosine similarity and top-k selection."}, stream=True, timeout=60)
        r.raise_for_status()
        # read some bytes
        for i, line in enumerate(r.iter_lines()):
            if i > 20:
                break
    dt = time.time() - t0
    print(json.dumps({"iters": iters, "secs": dt, "rps": iters/dt}))

if __name__ == "__main__":
    main()
