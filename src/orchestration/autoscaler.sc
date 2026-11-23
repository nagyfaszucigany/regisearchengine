#!/usr/bin/env scopes
// Scopes 0.18 script: autoscaler driver
fn main() {
  let rm = "./src/orchestration/resource_manager.sc"
  let metrics = host_collect_utilization()
  for m in metrics {
    let out = system_capture("ENV=prod " + rm, json_stringify(m))
    host_apply_scale(m["pool"].as_string(), json_parse(out)["next"].as_i32())
  }
}
main()
