import std.net.http.client (Client)
import std.net.http (Request, Response)
import std.net.http.headers (Headers)
import std.net.uri (Uri)
import std.time (unix_millis, sleep)
import std.string (to_lower)
import std.compression.gzip (decompress as gzip_decompress)
import std.compression.deflate (decompress as deflate_decompress)
import std.collections.hash_map (HashMap)
import robots (RobotsCache, RobotsDecision)

type FetchResponse {
  status: Int
  final_url: String
  domain: String
  headers: HashMap[String, String]
  body: String
}

type FetchError {
  Network { message: String }
  Disallowed { message: String }
  TooLarge { message: String }
  NotHtml { message: String }
  Status { code: Int }
}

type Fetcher {
  client: Client
  robots: RobotsCache
}

fn header_map(h: Headers) -> HashMap[String, String] {
  let mut m = HashMap[String, String].new()
  for pair in h.iter() {
    m.insert(to_lower(pair.key), pair.value)
  }
  m
}

fn decode_body(headers: HashMap[String, String], bytes: Array[Byte]) -> Result[String, FetchError] {
  let enc = headers.get("content-encoding").unwrap_or("")
  let mut out = bytes
  if to_lower(enc).contains("gzip") {
    match gzip_decompress(bytes) {
      case Result/Ok:
        out = gzip_decompress(bytes).unwrap()
      case Result/Err:
        return Result/Err { error: FetchError/Network { message: "gzip" } }
    }
  } else if to_lower(enc).contains("deflate") {
    match deflate_decompress(bytes) {
      case Result/Ok:
        out = deflate_decompress(bytes).unwrap()
      case Result/Err:
        return Result/Err { error: FetchError/Network { message: "deflate" } }
    }
  }
  match String.from_utf8(out) {
    case Result/Ok:
      Result/Ok { value: String.from_utf8(out).unwrap() }
    case Result/Err:
      Result/Err { error: FetchError/Network { message: "utf8" } }
  }
}

impl Fetcher {
  fn new() -> Fetcher {
    let c = Client.new()
    c.user_agent = "NeuralSearchBot/1.0 (+https://neuralsearch.ai/bot)"
    Fetcher { client: c, robots: RobotsCache.new() }
  }

  fn fetch(self, url: String) -> Result[FetchResponse, FetchError] {
    let mut attempts = 0
    let mut backoff = 1000
    loop {
      attempts = attempts + 1
      match self.fetch_once(url) {
        case Result/Ok:
          return self.fetch_once(url)
        case Result/Err:
          let e = self.fetch_once(url).error()
          match e {
            case FetchError/Status:
              let code = e.code
              if code == 429 || (code >= 500 && code <= 599) {
                if attempts < 4 {
                  sleep(backoff)
                  backoff = backoff * 2
                  continue
                }
              }
              return Result/Err { error: e }
            case FetchError/Network:
              if attempts < 4 {
                sleep(backoff)
                backoff = backoff * 2
                continue
              }
              return Result/Err { error: e }
            case _:
              return Result/Err { error: e }
          }
      }
    }
  }

  fn fetch_once(self, url: String) -> Result[FetchResponse, FetchError] {
    if to_lower(url).starts_with("http") == false {
      return Result/Err { error: FetchError/Network { message: "scheme" } }
    }

    match Uri.parse(url) {
      case Result/Ok:
        let u = Uri.parse(url).unwrap()
        let host = u.host.unwrap_or("")
        if host == "" {
          return Result/Err { error: FetchError/Network { message: "host" } }
        }
        let decision = self.robots.allowed(url, self.client.user_agent)
        match decision {
          case RobotsDecision/Disallow:
            return Result/Err { error: FetchError/Disallowed { message: "robots" } }
          case RobotsDecision/Allow:
            nil
        }

        let mut req = Request.get(url)
        req.headers.set("accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
        req.headers.set("accept-encoding", "gzip, deflate")
        req.timeout_millis = 30000
        req.max_redirects = 5

        let resp = self.client.send(req)
        match resp {
          case Result/Err:
            return Result/Err { error: FetchError/Network { message: "send" } }
          case Result/Ok:
            let r = resp.unwrap()
            let status = r.status_code
            if status < 200 || status > 299 {
              return Result/Err { error: FetchError/Status { code: status } }
            }
            let headers = header_map(r.headers)
            let ct = to_lower(headers.get("content-type").unwrap_or(""))
            if ct.contains("text/html") == false && ct.contains("application/xhtml+xml") == false {
              return Result/Err { error: FetchError/NotHtml { message: ct } }
            }
            let len = headers.get("content-length").unwrap_or("0").to_int()
            if len > 10485760 {
              return Result/Err { error: FetchError/TooLarge { message: "size" } }
            }
            let bytes = r.body_bytes()
            if bytes.size() > 10485760 {
              return Result/Err { error: FetchError/TooLarge { message: "size" } }
            }
            let body = decode_body(headers, bytes)
            match body {
              case Result/Err:
                return Result/Err { error: body.error() }
              case Result/Ok:
                let b = body.unwrap()
                Result/Ok { value: FetchResponse { status: status, final_url: r.final_url, domain: to_lower(host), headers: headers, body: b } }
            }
        }
      case Result/Err:
        Result/Err { error: FetchError/Network { message: "parse" } }
    }
  }
}