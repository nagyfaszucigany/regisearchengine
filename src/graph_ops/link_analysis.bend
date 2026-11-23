def hits(adj, num_iters):
  n = length(adj)
  if n == 0:
    return { hubs: [], authorities: [] }
  inv = replicate(n, [])
  i = 0
  while i < n:
    j = 0
    while j < length(adj[i]):
      v = adj[i][j]
      inv[v] = inv[v] + [i]
      j = j + 1
    i = i + 1
  hubs = replicate(n, 1.0)
  auth = replicate(n, 1.0)
  it = 0
  while it < num_iters:
    next_auth = replicate(n, 0.0)
    i = 0
    while i < n:
      j = 0
      while j < length(inv[i]):
        u = inv[i][j]
        next_auth[i] = next_auth[i] + hubs[u]
        j = j + 1
      i = i + 1
    norm_a = sqrt(reduce(next_auth, 0.0, fn (acc, x): acc + x*x))
    if norm_a > 0.0:
      next_auth = map(next_auth, fn (x): x / norm_a)
    next_hubs = replicate(n, 0.0)
    i = 0
    while i < n:
      j = 0
      while j < length(adj[i]):
        v = adj[i][j]
        next_hubs[i] = next_hubs[i] + next_auth[v]
        j = j + 1
      i = i + 1
    norm_h = sqrt(reduce(next_hubs, 0.0, fn (acc, x): acc + x*x))
    if norm_h > 0.0:
      next_hubs = map(next_hubs, fn (x): x / norm_h)
    auth = next_auth
    hubs = next_hubs
    it = it + 1
  return { hubs: hubs, authorities: auth }

def trustrank(adj, seeds, num_iters, damping):
  n = length(adj)
  if n == 0:
    return []
  seed_count = length(seeds)
  tele = replicate(n, 0.0)
  i = 0
  while i < seed_count:
    tele[seeds[i]] = 1.0 / to_f24(seed_count)
    i = i + 1
  scores = tele
  outdeg = map(adj, fn (ns): length(ns))
  it = 0
  while it < num_iters:
    next = map(tele, fn (x): (1.0 - damping) * x)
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