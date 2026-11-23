import std.time (unix_millis)
import std.collections.hash_map (HashMap)
import redis_resp3 (RedisClient, RedisValue)

type Scheduler {
  redis: RedisClient
}

fn interval_seconds(freq: String) -> Int {
  match freq {
    case "hourly":
      3600
    case "daily":
      86400
    case "weekly":
      604800
    case "monthly":
      2592000
    case _:
      86400
  }
}

fn priority_boost(meta: HashMap[String, String]) -> Int {
  match meta.get("pagerank") {
    case Option/Some:
      let pr = meta.get("pagerank").unwrap_or("0").to_float()
      if pr > 10.0 { 4 } else if pr > 1.0 { 2 } else { 0 }
    case Option/None:
      0
  }
}

impl Scheduler {
  fn new(redis_url: String) -> Scheduler {
    Scheduler { redis: RedisClient.new(redis_url) }
  }

  fn schedule_recrawl(self, url: String, freq: String, meta: HashMap[String, String]) {
    let base = interval_seconds(freq)
    let boost = priority_boost(meta)
    let adjusted = if boost > 0 { base / boost } else { base }
    let next_ms = unix_millis() + (adjusted * 1000)
    self.redis.cmd(["ZADD", "frontier:recrawl_schedule", next_ms.to_string(), url])
  }

  fn get_due_recrawls(self, limit: Int) -> Option[Array[String]] {
    let now = unix_millis()
    let v = self.redis.cmd(["ZRANGEBYSCORE", "frontier:recrawl_schedule", "-inf", now.to_string(), "LIMIT", "0", limit.to_string()])
    match v {
      case RedisValue/Array:
        let arr = v.as_array()
        let mut urls = Array[String].new()
        for item in arr {
          match item {
            case RedisValue/Bulk:
              urls.push(item.as_string())
            case _:
              nil
          }
        }
        if urls.size() == 0 {
          Option/None
        } else {
          let mut batch = Array[Array[String]].new()
          for u in urls {
            batch.push(["ZREM", "frontier:recrawl_schedule", u])
          }
          self.redis.pipeline(batch)
          Option/Some { value: urls }
        }
      case _:
        Option/None
    }
  }
}