def pagerank(adj, num_iters, damping):
  n = length(adj)
  if n == 0:
    return []
  base = (1.0 - damping) / to_f24(n)
  scores = replicate(n, 1.0 / to_f24(n))
  outdeg = map(adj, fn (ns): length(ns))
  it = 0
  while it < num_iters:
    next = replicate(n, base)
    i = 0
    while i < n:
      deg = outdeg[i]
      if deg > 0:
        share = damping * scores[i] / to_f24(deg)
        j = 0
        while j < deg:
          v = adj[i][j]
          next[v] = next[v] + share
          j = j + 1
      i = i + 1
    scores = next
    it = it + 1
  return scores

def personalized_pagerank(adj, seed_mask, num_iters, teleport_prob):
  n = length(adj)
  if n == 0:
    return []
  seed_count = reduce(seed_mask, 0, fn (acc, b): acc + (if b then 1 else 0))
  teleport = replicate(n, 0.0)
  i = 0
  while i < n:
    if seed_mask[i] && seed_count > 0:
      teleport[i] = 1.0 / to_f24(seed_count)
    i = i + 1
  scores = teleport
  outdeg = map(adj, fn (ns): length(ns))
  it = 0
  while it < num_iters:
    next = map(teleport, fn (x): teleport_prob * x)
    i = 0
    while i < n:
      deg = outdeg[i]
      if deg > 0:
        share = (1.0 - teleport_prob) * scores[i] / to_f24(deg)
        j = 0
        while j < deg:
          v = adj[i][j]
          next[v] = next[v] + share
          j = j + 1
      i = i + 1
    scores = next
    it = it + 1
  return scores