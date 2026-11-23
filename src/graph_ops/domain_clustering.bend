def kmeans_1d(points, k, max_iters):
  n = length(points)
  if n == 0 || k == 0:
    return { centroids: [], assign: [] }
  centroids = take(points, k)
  assign = replicate(n, 0)
  it = 0
  while it < max_iters:
    i = 0
    while i < n:
      best = 0
      best_d = abs(points[i] - centroids[0])
      c = 1
      while c < k:
        d = abs(points[i] - centroids[c])
        if d < best_d:
          best_d = d
          best = c
        c = c + 1
      assign[i] = best
      i = i + 1
    sums = replicate(k, 0.0)
    cnts = replicate(k, 0)
    i = 0
    while i < n:
      a = assign[i]
      sums[a] = sums[a] + points[i]
      cnts[a] = cnts[a] + 1
      i = i + 1
    c = 0
    while c < k:
      if cnts[c] > 0:
        centroids[c] = sums[c] / to_f24(cnts[c])
      c = c + 1
    it = it + 1
  return { centroids: centroids, assign: assign }

def cluster_domains_by_authority(domain_scores, num_clusters):
  scores = map(domain_scores, fn (x): x.score)
  km = kmeans_1d(scores, num_clusters, 25)
  out = []
  i = 0
  while i < length(domain_scores):
    out = out + [{ domain: domain_scores[i].domain, cluster: km.assign[i] }]
    i = i + 1
  return out