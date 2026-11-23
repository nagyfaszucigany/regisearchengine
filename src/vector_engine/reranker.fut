let softmax [n] (xs: [n]f32) : [n]f32 =
  let m = reduce max (-1.0e30f32) xs
  let exps = map (\x -> exp (x - m)) xs
  let s = reduce (+) 0f32 exps
  map (\x -> x / s) exps

let matmul [m][k][n] (a: [m][k]f32) (b: [k][n]f32) : [m][n]f32 =
  map (\row ->
    map (\j ->
      reduce (+) 0f32 (map2 (*) row (map (\r -> r[j]) b))
    ) (iota n)
  ) a

let attention [t][d] (q: [t][d]f32) (k: [t][d]f32) (v: [t][d]f32) : [t][d]f32 =
  let kt = transpose k
  let scores = matmul q kt
  let scale = 1f32 / sqrt (f32.d)
  let scaled = map (map (\x -> x * scale)) scores
  let weights = map softmax scaled
  matmul weights v

entry rerank_transformer [n][t][d] (pairs: [n][t][d]f32) : [n]f32 =
  let pooled = map (\x -> reduce (map2 (+)) (replicate d 0f32) x) pairs
  let norms = map (\x -> sqrt (reduce (+) 0f32 (map (\y -> y*y) x))) pooled
  let normed = map2 (\x nrm -> if nrm == 0f32 then x else map (\y -> y / nrm) x) pooled norms
  let w = replicate d 1f32
  map (\x -> reduce (+) 0f32 (map2 (*) x w)) normed