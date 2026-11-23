import redis_resp3 (RedisClient, RedisValue)
import std.crypto.hash (Hash)
import std.crypto.sha2 (Sha256)
import std.rand (Random)

fn hex_nibble(value: Int) -> Int {
  if value < 10 { 48 + value } else { 87 + value }
}

fn hex_encode(bytes: ref ByteArray) -> String {
  let out = ByteArray.new
  let size = bytes.size
  let mut index = 0

  while index < size {
    let byte = bytes.get(index)

    out.push(hex_nibble(byte >> 4))
    out.push(hex_nibble(byte & 15))
    index += 1
  }

  out.into_string
}

fn sha256_hex(input: String) -> String {
  let hasher = Sha256.new

  hasher.write(input.to_byte_array)
  hex_encode(hasher.finish)
}

type pub Dedup {
  let @redis: RedisClient
  let @random: Random
}

impl Dedup {
  fn pub static new(redis_url: String) -> Dedup {
    Dedup(redis: RedisClient.new(redis_url), random: Random.new)
  }

  fn pub hash_url(url: String) -> String {
    sha256_hex(url)
  }

  fn pub hash_content(content: String) -> String {
    sha256_hex(content)
  }

  fn mut bloom_exists(filter: String, hash: String) -> Bool {
    match @redis.cmd(['BF.EXISTS', filter, hash]) {
      case RedisValue.Int(number) -> number == 1
      case RedisValue.Bulk(text) -> text == '1'
      case _ -> false
    }
  }

  fn pub mut seen_url(url_hash: String) -> Bool {
    bloom_exists('frontier:visited_bloom', url_hash)
  }

  fn pub mut seen_content(content_hash: String) -> Bool {
    bloom_exists('frontier:content_bloom', content_hash)
  }

  fn pub mut mark_crawled(
    url_hash: String,
    content_hash: String,
    persist_exact: Bool,
  ) {
    let batch: Array[Array[String]] = []

    batch.push(['BF.ADD', 'frontier:visited_bloom', url_hash])
    batch.push(['BF.ADD', 'frontier:content_bloom', content_hash])

    if persist_exact and (@random.int_between(0, 100) == 0) {
      batch.push(['SADD', 'frontier:visited_exact', url_hash])
    }

    let _ = @redis.pipeline(batch)

    nil
  }

  fn pub mut mark_failed(url_hash: String) {
    let _ = @redis.cmd(['SADD', 'frontier:failed', url_hash])

    nil
  }
}
