import json
import argparse
from http.server import BaseHTTPRequestHandler, HTTPServer
from typing import Any, Dict

from modal_functions.common import log
from modal_functions.embedding_encode import handle_encode
from modal_functions.vector_search import handle_search
from modal_functions.graph_compute import handle_graph
from modal_functions.batch_indexer import index_documents

class Handler(BaseHTTPRequestHandler):
    server_version = "NeuralSearchModalDev/1.0"

    def _read_json(self) -> Dict[str, Any]:
        n = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(n) if n else b""
        try:
            return json.loads(raw.decode("utf-8") or "{}")
        except Exception:
            return {}

    def _send(self, code: int, obj: Dict[str, Any]) -> None:
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self) -> None:
        req = self._read_json()
        log("info", "modal_dev_request", path=self.path, size=len(json.dumps(req)))
        try:
            if self.path == "/encode":
                out = handle_encode(req)
                self._send(200, out)
                return
            if self.path == "/search":
                out = handle_search(req)
                self._send(200, out)
                return
            if self.path == "/graph":
                out = handle_graph(req)
                self._send(200, out)
                return
            if self.path == "/index":
                docs = req.get("docs", [])
                out = index_documents(docs if isinstance(docs, list) else [])
                self._send(200, out)
                return
            self._send(404, {"error": "not_found"})
        except Exception as e:
            log("error", "modal_dev_error", path=self.path, err=str(e))
            self._send(500, {"error": "internal_error", "detail": str(e)})

def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=9001)
    args = ap.parse_args()
    httpd = HTTPServer((args.host, args.port), Handler)
    log("info", "modal_dev_listening", host=args.host, port=args.port)
    httpd.serve_forever()

if __name__ == "__main__":
    main()
