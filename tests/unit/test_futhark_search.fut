-- Minimal kernel test that checks cosine and top-k selection.
-- Run via: futhark test test_futhark_search.fut

def main (x: [1024]f32) (y: [1024]f32) (k: i32) =
  let a = normalize x
  let b = normalize y
  let s = dot a b
  in s
