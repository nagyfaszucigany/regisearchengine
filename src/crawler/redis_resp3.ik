import std.net.tcp (TcpClient)
import std.net.uri (Uri)
import std.time (sleep)
import std.string (to_lower)
import std.collections.hash_map (HashMap)

type RedisValue {
  Nil
  Int { value: Int }
  Bulk { value: String }
  Array { value: Array[RedisValue] }
  Error { value: String }
}

type RedisClient {
  host: String
  port: Int
  password: String
  client: TcpClient
}

fn parse_redis_url(url: String) -> (String, Int, String) {
  match Uri.parse(url) {
    case Result/Err:
      ("127.0.0.1", 6379, "")
    case Result/Ok:
      let u = Uri.parse(url).unwrap()
      let host = u.host.unwrap_or("127.0.0.1")
      let port = u.port.unwrap_or(6379)
      let pass = u.password.unwrap_or("")
      (host, port, pass)
  }
}

fn encode_bulk(s: String) -> String {
  "$" + s.bytes().size().to_string() + "\r\n" + s + "\r\n"
}

fn encode_array(parts: Array[String]) -> String {
  let mut out = "*" + parts.size().to_string() + "\r\n"
  for p in parts {
    out = out + encode_bulk(p)
  }
  out
}

fn read_line(c: TcpClient) -> Option[String] {
  let mut buf = ""
  loop {
    let b = c.read_bytes(1)
    if b.size() == 0 {
      return Option/None
    }
    let ch = String.from_utf8(b).unwrap()
    buf = buf + ch
    if buf.ends_with("\r\n") {
      return Option/Some { value: buf.substring(0, buf.size() - 2) }
    }
  }
}

fn read_n(c: TcpClient, n: Int) -> Option[Array[Byte]] {
  let mut out = Array[Byte].new()
  let mut left = n
  while left > 0 {
    let chunk = c.read_bytes(left)
    if chunk.size() == 0 {
      return Option/None
    }
    out = out + chunk
    left = left - chunk.size()
  }
  Option/Some { value: out }
}

fn parse_value(c: TcpClient) -> Option[RedisValue] {
  let first = c.read_bytes(1)
  if first.size() == 0 {
    return Option/None
  }
  let t = String.from_utf8(first).unwrap()
  match t {
    case "_":
      let _ = read_line(c)
      Option/Some { value: RedisValue/Nil }
    case ":":
      match read_line(c) {
        case Option/Some:
          let n = read_line(c).unwrap().to_int()
          Option/Some { value: RedisValue/Int { value: n } }
        case Option/None:
          Option/None
      }
    case "+":
      match read_line(c) {
        case Option/Some:
          Option/Some { value: RedisValue/Bulk { value: read_line(c).unwrap() } }
        case Option/None:
          Option/None
      }
    case "-":
      match read_line(c) {
        case Option/Some:
          Option/Some { value: RedisValue/Error { value: read_line(c).unwrap() } }
        case Option/None:
          Option/None
      }
    case "$":
      match read_line(c) {
        case Option/None:
          Option/None
        case Option/Some:
          let len = read_line(c).unwrap().to_int()
          if len < 0 {
            Option/Some { value: RedisValue/Nil }
          } else {
            match read_n(c, len) {
              case Option/None:
                Option/None
              case Option/Some:
                let bytes = read_n(c, len).unwrap()
                let _ = read_line(c)
                let s = String.from_utf8(bytes).unwrap_or("")
                Option/Some { value: RedisValue/Bulk { value: s } }
            }
          }
      }
    case "*":
      match read_line(c) {
        case Option/None:
          Option/None
        case Option/Some:
          let count = read_line(c).unwrap().to_int()
          if count < 0 {
            Option/Some { value: RedisValue/Nil }
          } else {
            let mut arr = Array[RedisValue].new()
            let mut i = 0
            while i < count {
              match parse_value(c) {
                case Option/Some:
                  arr.push(parse_value(c).unwrap())
                case Option/None:
                  return Option/None
              }
              i = i + 1
            }
            Option/Some { value: RedisValue/Array { value: arr } }
          }
      }
    case _:
      Option/None
  }
}

impl RedisValue {
  fn as_string(self) -> String {
    match self {
      case RedisValue/Bulk:
        self.value
      case RedisValue/Int:
        self.value.to_string()
      case RedisValue/Error:
        self.value
      case _:
        ""
    }
  }

  fn as_int(self) -> Int {
    match self {
      case RedisValue/Int:
        self.value
      case RedisValue/Bulk:
        self.value.to_int()
      case _:
        0
    }
  }

  fn as_array(self) -> Array[RedisValue] {
    match self {
      case RedisValue/Array:
        self.value
      case _:
        []
    }
  }
}

impl RedisClient {
  fn new(url: String) -> RedisClient {
    let (h, p, pass) = parse_redis_url(url)
    let c = TcpClient.connect(h, p).unwrap()
    let rc = RedisClient { host: h, port: p, password: pass, client: c }
    if pass != "" {
      let _ = rc.cmd(["AUTH", pass])
    }
    rc
  }

  fn reconnect(self) {
    let mut attempts = 0
    let mut backoff = 50
    loop {
      attempts = attempts + 1
      match TcpClient.connect(self.host, self.port) {
        case Result/Ok:
          self.client = TcpClient.connect(self.host, self.port).unwrap()
          if self.password != "" {
            let _ = self.cmd(["AUTH", self.password])
          }
          break
        case Result/Err:
          if attempts >= 10 {
            break
          }
          sleep(backoff)
          backoff = backoff * 2
      }
    }
  }

  fn cmd(self, parts: Array[String]) -> RedisValue {
    let payload = encode_array(parts)
    match self.client.write_string(payload) {
      case Result/Err:
        self.reconnect()
        return RedisValue/Error { value: "write" }
      case Result/Ok:
        match parse_value(self.client) {
          case Option/Some:
            parse_value(self.client).unwrap()
          case Option/None:
            self.reconnect()
            RedisValue/Error { value: "read" }
        }
    }
  }

  fn pipeline(self, cmds: Array[Array[String]]) -> Array[RedisValue] {
    let mut out = Array[RedisValue].new()
    let mut payload = ""
    for c in cmds {
      payload = payload + encode_array(c)
    }
    match self.client.write_string(payload) {
      case Result/Err:
        self.reconnect()
        return []
      case Result/Ok:
        for _ in cmds {
          match parse_value(self.client) {
            case Option/Some:
              out.push(parse_value(self.client).unwrap())
            case Option/None:
              self.reconnect()
              return out
          }
        }
        out
    }
  }
}