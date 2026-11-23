let l2sq [n] (a: [n]f32) (b: [n]f32) : f32 =
  reduce (+) 0f32 (map2 (\x y -> let d = x-y in d*d) a b)

let argmin [m] (xs: [m]f32) : i64 =
  let idx = iota m
  let pairs = zip xs (map i64 idx)
  let sorted = sort_by (\(v,i) -> v) pairs
  snd (sorted[0])

let mean_vec [m][n] (xs: [m][n]f32) : [n]f32 =
  let sums = reduce (map2 (+)) (replicate n 0f32) xs
  map (\x -> x / (f32.m)) sums

let update_centroids [k][m][n] (points: [m][n]f32) (assign: [m]i64) : [k][n]f32 =
  let idx = iota k
  map (\c ->
    let mask = map (\a -> a == (i64.c)) assign
    let chosen = compress mask points
    if length chosen == 0 then points[0] else mean_vec chosen
  ) idx

entry assign_to_clusters [k][m][n] (centroids: [k][n]f32) (points: [m][n]f32) : [m]i64 =
  map (\p ->
    let dists = map (\c -> l2sq p c) centroids
    argmin dists
  ) points

entry kmeans [k][m][n] (points: [m][n]f32) (max_iter: i64) (tolerance: f32) : ([k][n]f32, [m]i64) =
  let cent0 = take k points
  let loop (iter: i64, cent: [k][n]f32) =
    if iter >= max_iter then
      let asg = assign_to_clusters cent points
      (cent, asg)
    else
      let asg = assign_to_clusters cent points
      let cent2 = update_centroids points asg
      let delta = reduce (+) 0f32 (map2 (\a b -> l2sq a b) cent cent2)
      if delta <= tolerance then
        (cent2, asg)
      else
        loop (iter+1i64) cent2
  loop 0i64 cent0

entry build_ivf_index [k][m] (assign: [m]i64) (doc_ids: [m]i64) : [k][]i64 =
  let idx = iota k
  map (\c ->
    let mask = map (\a -> a == (i64.c)) assign
    compress mask doc_ids
  ) idx