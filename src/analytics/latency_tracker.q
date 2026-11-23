/ derived latency views
latency_p95:{[window_ms]
  t:.z.p - 0D00:00:00.001*window_ms;
  v: latency where ts>t;
  if[0=count v; :0N];
  :0.95 quantile v[`ms]
}
