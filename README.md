# Neural Search Engine

End-to-end neural search with streaming responses (`/search` over SSE), hybrid RAG routing via **Cerebras Inference**, GPU compute on **Modal**, caching/state in **Dragonfly**, and telemetry in **KDB+/q**.

## Components

- **Gateway (Zig)**: `/search` (SSE), `/health`, `/stats`. Routes to Cerebras models and builds RAG context from Modal vector search results. Caches answers in Dragonfly.
- **Crawler (Inko)**: high-concurrency fetch/parse/dedup pipeline, politeness + robots, state in Dragonfly.
- **Preprocessing (C, built via CMake)**: HTML cleaning, Unicode normalization (ICU), tokenizer (WordPiece + BPE), batch pipeline.
- **Vector engine (Futhark)**: cosine, top-k selection, IVF, PQ, kmeans++ builder, reranker kernels.
- **Graph ops (Bend)**: PageRank, HITS, BFS, CC, SimRank, TrustRank, Katz, Betweenness, Louvain, knowledge-graph build/query.
- **Telemetry (KDB+/q)**: JSON-line listener + tables + latency/user analytics.
- **Modal functions (Python)**: embedding encode, vector search, graph compute, batch indexer.

## Quick start (dev)

You will run real services locally: **Dragonfly**, **Postgres**, **MinIO**, **KDB+**; and you will run the **same Modal function codepaths** locally (CPU fallback) through the included dev server. The gateway keeps the same request/response contracts and client code.

### 1) Prerequisites

Install toolchains:

- Zig
- Inko
- Futhark + OpenCL runtime
- Bend + CUDA toolkit
- .NET SDK
- KDB+ (q)
- CMake + GCC/Clang
- ICU development headers/libraries
- Python 3.11+

Services (Docker is the simplest):

- Dragonfly
- Postgres
- MinIO

### 2) Environment

Copy the example and edit keys/URLs:

```bash
cp configs/dev.env.example .env
```

Export it:

```bash
set -a
source .env
set +a
```

### 3) Start dependencies (example commands)

Dragonfly:

```bash
docker run --rm -p 6379:6379 docker.dragonflydb.io/dragonflydb/dragonfly
```

Postgres:

```bash
docker run --rm -p 5432:5432 -e POSTGRES_PASSWORD=postgres -e POSTGRES_DB=neural_search postgres:16
```

MinIO:

```bash
docker run --rm -p 9000:9000 -p 9001:9001 -e MINIO_ROOT_USER=minioadmin -e MINIO_ROOT_PASSWORD=minioadmin minio/minio server /data --console-address :9001
```

KDB telemetry listener:

```bash
make monitoring
```

### 4) Build everything

```bash
make build
```

### 5) Run gateway + local Modal dev server (CPU fallback)

```bash
make dev
```

Gateway listens on `http://127.0.0.1:${GATEWAY_PORT}`.

### 6) End-to-end search (SSE)

```bash
curl -N -X POST "http://127.0.0.1:${GATEWAY_PORT}/search" \
  -H "Content-Type: application/json" \
  -d '{"query":"Explain IVF vs PQ and when to use each.","deep_research":true}'
```

The response streams `data:` events and terminates with `data: [DONE]`.

## Production deploy

### Modal

Authenticate and deploy:

```bash
./scripts/deploy_modal.sh
```

Set `MODAL_*_URL` in `configs/prod.env.example` to your deployed endpoints.

### Gateway

Build:

```bash
./scripts/build_zig.sh
```

Run the produced binary (`src/gateway/zig-out/bin/neural_search_gateway`) under systemd/Kubernetes and provide environment variables.

### Crawler

Build and run:

```bash
./scripts/build_inko.sh
./scripts/deploy_crawler.sh
```

## Monitoring

Start the KDB listener:

```bash
./scripts/start_monitoring.sh
```

Grafana dashboards and alert rules are under `configs/grafana/`.

## Tests

Run all suites:

```bash
make test
```

- Unit tests: Zig router heuristics, Inko frontier/dedup, Futhark kernel checks, Bend pagerank checks
- Integration: gateway `/search` SSE, crawler pipeline, full search flow
- Performance: gateway benchmark + vector search microbench
- Stress: crawler and search stress scripts

## Environment variables (high-level)

See `configs/dev.env.example` and `configs/prod.env.example` for the authoritative list.
