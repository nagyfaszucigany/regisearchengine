entry pad_sequences [b] (lengths: [b]i64) (max_len: i64) : [b][max_len]i64 =
  map (\l ->
    let ll = if l < 0i64 then 0i64 else if l > max_len then max_len else l
    let seq = iota ll
    let pad = replicate (max_len-ll) 0i64
    concat seq pad
  ) lengths

entry create_attention_masks [b][t] (tokens: [b][t]i64) : [b][t]i64 =
  map (\row -> map (\x -> if x == 0i64 then 0i64 else 1i64) row) tokens

entry positional_encoding [t][d] (positions: [t]f32) : [t][d]f32 =
  map (\p ->
    map (\i ->
      let ii = f32.i
      let denom = pow 10000f32 ((2f32 * floor (ii/2f32)) / f32.d)
      if (i % 2) == 0 then sin (p/denom) else cos (p/denom)
    ) (iota d)
  ) positions

entry layer_norm [b][d] (x: [b][d]f32) (eps: f32) : [b][d]f32 =
  map (\row ->
    let mu = (reduce (+) 0f32 row) / (f32.d)
    let var = (reduce (+) 0f32 (map (\v -> let dv = v-mu in dv*dv) row)) / (f32.d)
    let inv = 1f32 / sqrt (var + eps)
    map (\v -> (v - mu) * inv) row
  ) x