import std.net.http.client (Client)
import std.net.http (Request)
import std.net.uri (Uri)
import std.time (unix_millis)
import std.string (to_lower)
import std.collections.hash_map (HashMap)
import std.regex (Regex)

type RobotsDecision {
  Allow
  Disallow
}

type RobotsRules {
  fetched_at_ms: Int
  crawl_delay_ms: Int
  disallow: Array[String]
}

type RobotsCache {
  client: Client
  rules: HashMap[String, RobotsRules]
}

fn parse_robots(txt: String, ua: String) -> RobotsRules {
  let lines = txt.split("\n")
  let mut current_applies = false
  let mut disallow = Array[String].new()
  let mut crawl_delay_ms = 0
  for raw in lines {
    let line = raw.split("#")[0].trim()
    if line == "" {
      continue
    }
    let parts = line.split(":", 2)
    if parts.size() != 2 {
      continue
    }
    let key = to_lower(parts[0].trim())
    let val = parts[1].trim()
    if key == "user-agent" {
      let v = to_lower(val)
      let u = to_lower(ua)
      current_applies = (v == "*" || u.contains(v))
    } else if key == "disallow" {
      if current_applies {
        disallow.push(val)
      }
    } else if key == "crawl-delay" {
      if current_applies {
        let d = val.to_float()
        crawl_delay_ms = (d * 1000.0).to_int()
      }
    }
  }
  RobotsRules { fetched_at_ms: unix_millis(), crawl_delay_ms: crawl_delay_ms, disallow: disallow }
}

fn is_allowed_path(rules: RobotsRules, path: String) -> Bool {
  let p = path
  for d in rules.disallow {
    if d == "" {
      continue
    }
    if p.starts_with(d) {
      return false
    }
  }
  true
}

impl RobotsCache {
  fn new() -> RobotsCache {
    RobotsCache { client: Client.new(), rules: HashMap[String, RobotsRules].new() }
  }

  fn allowed(self, url: String, ua: String) -> RobotsDecision {
    match Uri.parse(url) {
      case Result/Err:
        RobotsDecision/Allow
      case Result/Ok:
        let u = Uri.parse(url).unwrap()
        let host = u.host.unwrap_or("")
        if host == "" {
          return RobotsDecision/Allow
        }
        let now = unix_millis()
        match self.rules.get(host) {
          case Option/Some:
            let rr = self.rules.get(host).unwrap()
            if now - rr.fetched_at_ms < 86400000 {
              let path = u.path.unwrap_or("/")
              if is_allowed_path(rr, path) {
                RobotsDecision/Allow
              } else {
                RobotsDecision/Disallow
              }
            } else {
              self.fetch_and_check(u, ua)
            }
          case Option/None:
            self.fetch_and_check(u, ua)
        }
    }
  }

  fn fetch_and_check(self, u: Uri, ua: String) -> RobotsDecision {
    let host = u.host.unwrap_or("")
    let scheme = u.scheme.unwrap_or("https")
    let robots_url = scheme + "://" + host + "/robots.txt"
    let mut req = Request.get(robots_url)
    req.timeout_millis = 5000
    let resp = self.client.send(req)
    match resp {
      case Result/Err:
        RobotsDecision/Allow
      case Result/Ok:
        let r = resp.unwrap()
        if r.status_code < 200 || r.status_code > 299 {
          RobotsDecision/Allow
        } else {
          let txt = r.body_string()
          let rr = parse_robots(txt, ua)
          self.rules.insert(host, rr)
          let path = u.path.unwrap_or("/")
          if is_allowed_path(rr, path) {
            RobotsDecision/Allow
          } else {
            RobotsDecision/Disallow
          }
        }
    }
  }
}