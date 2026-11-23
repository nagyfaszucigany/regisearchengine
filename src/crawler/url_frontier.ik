import std.net.uri (Uri)
import std.time (unix_millis)
import std.string (to_lower)
import std.collections.hash_map (HashMap)
import redis_resp3 (RedisClient, RedisValue)

type UrlFrontier {
  redis: RedisClient
}

fn extract_domain(url: String) -> Option[String] {
  match Uri.parse(url) {
    case Result/Ok:
      let u = Uri.parse(url).unwrap()
      match u.host {
        case Option/Some:
          Option/Some { value: to_lower(u.host.unwrap()) }
        case Option/None:
          Option/None
      }
    case Result/Err:
      Option/None
  }
}

fn normalize_url(url: String) -> Option[String] {
  match Uri.parse(url) {
    case Result/Ok:
      let u = Uri.parse(url).unwrap()
      match u.scheme {
        case Option/Some:
          let s = to_lower(u.scheme.unwrap())
          if s != "http" && s != "https" {
            return Option/None
          }
        case Option/None:
          return Option/None
      }
      let mut nu = u
      nu.fragment = Option/None
      Option/Some { value: nu.to_string() }
    case Result/Err:
      Option/None
  }
}

fn is_disallowed_scheme(url: String) -> Bool {
  let s = to_lower(url)
  s.starts_with("javascript:") || s.starts_with("mailto:") || s.starts_with("data:") || s.starts_with("tel:") || s.starts_with("ftp:")
}

impl UrlFrontier {
  fn new(redis_url: String) -> UrlFrontier {
    UrlFrontier { redis: RedisClient.new(redis_url) }
  }

  fn add_urls(self, urls: Array[String]) {
    let mut batch = Array[Array[String]].new()
    for u in urls {
      if is_disallowed_scheme(u) {
        continue
      }
      match normalize_url(u) {
        case Option/Some:
          let nu = normalize_url(u).unwrap()
          match extract_domain(nu) {
            case Option/Some:
              let d = extract_domain(nu).unwrap()
              batch.push(["LPUSH", "frontier:queue", nu])
              batch.push(["SADD", "frontier:domains", d])
            case Option/None:
              nil
          }
        case Option/None:
          nil
      }
    }
    if batch.size() > 0 {
      self.redis.pipeline(batch)
    }
  }

  fn pop_url(self) -> Option[String] {
    let v = self.redis.cmd(["RPOP", "frontier:queue"])
    match v {
      case RedisValue/Nil:
        Option/None
      case RedisValue/Bulk:
        let url = v.as_string()
        match extract_domain(url) {
          case Option/Some:
            let domain = extract_domain(url).unwrap()
            let ts_key = "frontier:rate_limit"
            let last = self.redis.cmd(["HGET", ts_key, domain])
            let now = unix_millis()
            match last {
              case RedisValue/Nil:
                self.redis.cmd(["HSET", ts_key, domain, now.to_string()])
                Option/Some { value: url }
              case RedisValue/Bulk:
                let last_ms = last.as_string().to_int()
                if now - last_ms < 1000 {
                  self.redis.cmd(["LPUSH", "frontier:queue", url])
                  Option/None
                } else {
                  self.redis.cmd(["HSET", ts_key, domain, now.to_string()])
                  Option/Some { value: url }
                }
              case _:
                self.redis.cmd(["HSET", ts_key, domain, now.to_string()])
                Option/Some { value: url }
            }
          case Option/None:
            Option/None
        }
      case _:
        Option/None
    }
  }

  fn size(self) -> Int {
    let v = self.redis.cmd(["LLEN", "frontier:queue"])
    match v {
      case RedisValue/Int:
        v.as_int().to_int()
      case RedisValue/Bulk:
        v.as_string().to_int()
      case _:
        0
    }
  }

  fn add_priority(self, url: String, score: Float) {
    if is_disallowed_scheme(url) {
      return
    }
    match normalize_url(url) {
      case Option/Some:
        let nu = normalize_url(url).unwrap()
        self.redis.cmd(["ZADD", "frontier:priority", score.to_string(), nu])
      case Option/None:
        nil
    }
  }

  fn pop_priority(self) -> Option[String] {
    let v = self.redis.cmd(["ZPOPMAX", "frontier:priority"])
    match v {
      case RedisValue/Array:
        let arr = v.as_array()
        if arr.size() >= 2 {
          match arr[0] {
            case RedisValue/Bulk:
              Option/Some { value: arr[0].as_string() }
            case _:
              Option/None
          }
        } else {
          Option/None
        }
      case _:
        Option/None
    }
  }
}