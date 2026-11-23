type doc_id = i64

let dot [n] (a: [n]f32) (b: [n]f32) : f32 =
  reduce (+) 0f32 (map2 (*) a b)

let norm [n] (a: [n]f32) : f32 =
  sqrt (reduce (+) 0f32 (map (\x -> x*x) a))

let normalize [n] (a: [n]f32) : [n]f32 =
  let na = norm a
  if na == 0f32 then a else map (\x -> x/na) a

let cosine_similarity [n] (a: [n]f32) (b: [n]f32) : f32 =
  let aa = normalize a
  let bb = normalize b
  dot aa bb

let batch_cosine [m][n] (query: [n]f32) (docs: [m][n]f32) : [m]f32 =
  let qn = normalize query
  map (\d -> dot qn (normalize d)) docs

-- Insert (id,score) into a fixed-size top-k buffer kept in ascending score order.
let insert_topk [k] (ids: [k]doc_id) (scores: [k]f32) (id: doc_id) (s: f32) : ([k]doc_id, [k]f32) =
  if s <= scores[0] then (ids, scores) else
    let ids' = ids with [0] = id
    let scores' = scores with [0] = s
    -- bubble up to restore ascending order
    let step (st: ([k]doc_id, [k]f32)) (i: i32) =
      let (ii, ss) = st
      let a = i
      let b = i + 1
      let swap = ss[a] > ss[b]
      let ii' = if swap then (ii with [a] = ii[b], [b] = ii[a]) else ii
      let ss' = if swap then (ss with [a] = ss[b], [b] = ss[a]) else ss
      (ii', ss')
    in
    loop st = (ids', scores') for i in 0 .. < (k-1) do
      step st i

let top_k [m] (k_in: i64) (scores_in: [m]f32) (ids_in: [m]doc_id) : ([]doc_id, []f32) =
  let k = if k_in < 0i64 then 0i64 else if k_in > (i64.m) then (i64.m) else k_in
  if k == 0i64 then ([], []) else
    let kk: i32 = i32 k
    let init_ids = replicate kk (0i64)
    let init_scores = replicate kk (-3.4e38f32)
    let folder (st: ([kk]doc_id, [kk]f32)) (pair: (f32, doc_id)) =
      let (s,id) = pair
      insert_topk st.0 st.1 id s
    let (ids_asc, scores_asc) = reduce folder (init_ids, init_scores) (zip scores_in ids_in)
    -- return in descending order
    let ids = reverse ids_asc
    let ss = reverse scores_asc
    (ids, ss)

entry search [m][n] (query: [n]f32) (docs: [m][n]f32) (ids: [m]doc_id) (k: i64) : ([]doc_id, []f32) =
  let scores = batch_cosine query docs
  top_k k scores ids

entry batch_search [q][m][n] (queries: [q][n]f32) (docs: [m][n]f32) (ids: [m]doc_id) (k: i64) : [q]([]doc_id, []f32) =
  map (\qq -> search qq docs ids k) queries

let top_nprobe_centroids [c][n] (query: [n]f32) (centroids: [c][n]f32) (nprobe: i64) : []i64 =
  let scores = batch_cosine query centroids
  let idx = map i64 (iota c)
  let (ii, _) = top_k nprobe scores idx
  ii

entry ivf_search [c][n][m] (query: [n]f32)
                      (centroids: [c][n]f32)
                      (doc_ids: [m]doc_id)
                      (doc_vecs: [m][n]f32)
                      (assignments: [m]i64)
                      (nprobe: i64)
                      (k: i64) : ([]doc_id, []f32) =
  let probes = top_nprobe_centroids query centroids nprobe
  let mask = map (\a -> any (\p -> p == a) probes) assignments
  let cand_ids = compress mask doc_ids
  let cand_vecs = compress mask doc_vecs
  let scores = batch_cosine query cand_vecs
  top_k k scores cand_ids
