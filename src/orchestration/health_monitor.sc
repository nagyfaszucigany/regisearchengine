#!/usr/bin/env scopes
// Scopes 0.18 script: health monitor
fn http_get(url: string) -> string { host_http_get(url) }

fn main() {
  let gateway = getenv_or("GATEWAY_HEALTH_URL", "http://127.0.0.1:8080/health")
  let body = http_get(gateway)
  if body.find(""ok"") < 0 { panic("gateway_unhealthy") }
  print("ok")
}
main()
