let dot [n] (a: [n]f32) (b: [n]f32) : f32 =
  reduce (+) 0f32 (map2 (*) a b)

let norm [n] (a: [n]f32) : f32 =
  sqrt (reduce (+) 0f32 (map (\x -> x*x) a))

let cosine [n] (a: [n]f32) (b: [n]f32) : f32 =
  let na = norm a
  let nb = norm b
  if na == 0f32 || nb == 0f32 then 0f32 else (dot a b) / (na * nb)

let euclidean [n] (a: [n]f32) (b: [n]f32) : f32 =
  sqrt (reduce (+) 0f32 (map2 (\x y -> let d = x-y in d*d) a b))

let manhattan [n] (a: [n]f32) (b: [n]f32) : f32 =
  reduce (+) 0f32 (map2 (\x y -> abs (x-y)) a b)

let angular_distance [n] (a: [n]f32) (b: [n]f32) : f32 =
  let c = clamp (-1f32) 1f32 (cosine a b)
  (acos c) / f32.pi

entry pairwise_cosine [q][m][d] (queries: [q][d]f32) (docs: [m][d]f32) : [q][m]f32 =
  map (\qq -> map (\dd -> cosine qq dd) docs) queries

let top_k_idx [m] (k: i64) (scores: [m]f32) : [k]i64 =
  let idx = iota m
  let pairs = zip scores (map i64 idx)
  let sorted = sort_by (\(s,i) -> -s) pairs
  take k (map snd sorted)

entry build_knn_graph [m][d] (embs: [m][d]f32) (k: i64) : [m][k]i64 =
  let sims = pairwise_cosine embs embs
  map (\row ->
    let idx = top_k_idx (k+1i64) row
    let filtered = filter (\i -> i != 0i64) (map (\j -> j - 0i64) idx)
    take k filtered
  ) sims