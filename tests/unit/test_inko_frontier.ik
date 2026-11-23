import url_frontier (UrlFrontier)
import redis_resp3 (RedisClient)
import std.net.address (Address)
import std.net.tcp (TcpStream)

fn main {
  let addr = Address.parse("127.0.0.1:6379").unwrap()
  let stream = TcpStream.connect(addr).unwrap()
  let redis = RedisClient.new(stream)
  let frontier = UrlFrontier.new(redis, "test_frontier")

  frontier.push("https://example.com/".to_string()).unwrap()
  let u = frontier.pop().unwrap()
  if u.is_none() {
    panic("frontier_pop_failed")
  }
  print(u.unwrap())
}
