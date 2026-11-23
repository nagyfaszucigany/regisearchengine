import std.crypto.sha2 (sha256)
import std.encoding.hex (encode as hex_encode)
import redis_resp3 (RedisClient, RedisValue)
import std.random (rand_u32)

type Dedup {
  redis: RedisClient
}

impl Dedup {
  fn new(redis_url: String) -> Dedup {
    Dedup { redis: RedisClient.new(redis_url) }
  }

  fn hash_url(self, url: String) -> String {
    hex_encode(sha256(url.bytes()))
  }

  fn hash_content(self, content: String) -> String {
    hex_encode(sha256(content.bytes()))
  }

  fn seen_url(self, url_hash: String) -> Bool {
    let v = self.redis.cmd(["BF.EXISTS", "frontier:visited_bloom", url_hash])
    match v {
      case RedisValue/Int:
        v.as_int() == 1
      case RedisValue/Bulk:
        v.as_string() == "1"
      case _:
        false
    }
  }

  fn seen_content(self, content_hash: String) -> Bool {
    let v = self.redis.cmd(["BF.EXISTS", "frontier:content_bloom", content_hash])
    match v {
      case RedisValue/Int:
        v.as_int() == 1
      case RedisValue/Bulk:
        v.as_string() == "1"
      case _:
        false
    }
  }

  fn mark_crawled(self, url_hash: String, content_hash: String, persist_exact: Bool) {
    let mut batch = Array[Array[String]].new()
    batch.push(["BF.ADD", "frontier:visited_bloom", url_hash])
    batch.push(["BF.ADD", "frontier:content_bloom", content_hash])
    if persist_exact {
      let r = rand_u32() % 100
      if r == 0 {
        batch.push(["SADD", "frontier:visited_exact", url_hash])
      }
    }
    self.redis.pipeline(batch)
  }

  fn mark_failed(self, url_hash: String) {
    self.redis.cmd(["SADD", "frontier:failed", url_hash])
  }
}