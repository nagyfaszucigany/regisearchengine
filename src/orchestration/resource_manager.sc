#!/usr/bin/env scopes
// Scopes 0.18 script: resource manager for autoscaling policies

type Pool { name: string, min: i32, max: i32, target_util: f32 }

let modal_embed = Pool{ name: "modal_embedding", min: 1, max: 32, target_util: 0.70 }
let modal_search = Pool{ name: "modal_search", min: 1, max: 16, target_util: 0.65 }

fn decide_scale(current: i32, util: f32, p: Pool) -> i32 {
  if util > p.target_util && current < p.max { current + 1 }
  else if util < p.target_util*0.5 && current > p.min { current - 1 }
  else { current }
}

fn main() {
  // This script is designed to be called by a scheduler with JSON input on stdin:
  // { "pool":"modal_embedding", "current":4, "util":0.82 }
  let input = read_all_stdin()
  let j = json_parse(input)
  let pool = j["pool"].as_string()
  let current = j["current"].as_i32()
  let util = j["util"].as_f32()
  let p = (pool == modal_embed.name) ? modal_embed : modal_search
  let next = decide_scale(current, util, p)
  print(json_stringify({ "next": next }))
}
main()
