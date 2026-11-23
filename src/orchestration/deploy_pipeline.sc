#!/usr/bin/env scopes
// Scopes 0.18 script: deployment pipeline orchestrator

let env = getenv_or("ENV", "dev")

fn run(cmd: string) {
  let rc = system(cmd)
  if rc != 0 { panic("command_failed: " + cmd) }
}

fn main() {
  if env == "dev" {
    run("./scripts/deploy_gateway.sh --dev")
  } else {
    run("./scripts/deploy_modal.sh")
    run("./scripts/deploy_gateway.sh")
    run("./scripts/deploy_crawler.sh")
  }
}
main()
