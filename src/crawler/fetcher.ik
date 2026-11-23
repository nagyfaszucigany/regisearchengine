import std.net.http.client (Client)
import std.net.http.header (HeaderMap)
import std.process (sleep)
import std.time (Duration)
import std.uri (Uri)
import robots (RobotsCache, RobotsDecision)

let USER_AGENT = 'NeuralSearchBot/1.0 (+https://neuralsearch.ai/bot)'
let ACCEPT = 'text/html,application/xhtml+xml'
let MAX_BODY = 10485760
let MAX_CHUNK = 65536
let MAX_ATTEMPTS = 4
let MAX_REDIRECTS = 5
let MAX_BACKOFF = 30000
let MAX_WAIT = 60000

type pub FetchResponse {
  let pub @status: Int
  let pub @final_url: String
  let pub @domain: String
  let pub @headers: Map[String, String]
  let pub @body: String
}

type pub enum FetchError {
  case Network(String)
  case InvalidUrl(String)
  case Disallowed(String)
  case Redirect(String)
  case TooLarge(String)
  case NotHtml(String)
  case Encoding(String)
  case Status(Int, Option[Int])
}

fn parse_int(value: String) -> Option[Int] {
  Int.parse(value, radix: 10)
}

fn header_value(headers: ref Map[String, String], name: String) -> Option[String] {
  match headers.opt(name) {
    case Some(value) -> Some(value.to_string)
    case None -> None
  }
}

fn header_separator(name: String) -> String {
  if name == 'set-cookie' { "\n" } else { ', ' }
}

fn header_map(headers: ref HeaderMap) -> Map[String, String] {
  let map: Map[String, String] = Map.new

  for (name, value) in headers.iter {
    let key = name.to_lower
    let combined = match header_value(map, key.clone) {
      case Some(existing) -> existing + header_separator(key.clone) + value
      case None -> value.to_string
    }

    map.set(key, combined)
  }

  map
}

fn starts_with_digit?(value: ref String) -> Bool {
  let digits = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9']

  for digit in digits.iter {
    if value.starts_with?(digit) { return true }
  }

  false
}

fn has_prefix?(value: ref String, prefixes: ref Array[String]) -> Bool {
  for prefix in prefixes.iter {
    if value.starts_with?(prefix) { return true }
  }

  false
}

fn octet(octets: ref Array[Int], index: Int) -> Int {
  match octets.opt(index) {
    case Some(value) -> value
    case None -> 0
  }
}

fn ipv4_octets(name: ref String) -> Option[Array[Int]] {
  let parts = name.split('.').to_array

  if parts.size != 4 { return None }

  let octets: Array[Int] = []

  for part in parts.iter {
    if starts_with_digit?(part) == false { return None }
    if part.size > 1 and part.starts_with?('0') { return None }

    match parse_int(part.to_string) {
      case Some(value) -> {
        if value < 0 or value > 255 { return None }

        octets.push(value)
      }
      case None -> return None
    }
  }

  Some(octets)
}

fn blocked_ipv4?(octets: ref Array[Int]) -> Bool {
  let a = octet(octets, 0)
  let b = octet(octets, 1)
  let c = octet(octets, 2)

  a == 0
    or a == 10
    or a == 127
    or a >= 224
    or (a == 169 and b == 254)
    or (a == 172 and b >= 16 and b <= 31)
    or (a == 192 and b == 168)
    or (a == 192 and b == 0 and c == 0)
    or (a == 100 and b >= 64 and b <= 127)
    or (a == 198 and (b == 18 or b == 19))
}

fn blocked_ipv6?(name: String) -> Bool {
  let value = if name.starts_with?('[') and name.ends_with?(']') {
    name.slice(1, name.size - 2)
  } else {
    name
  }

  let prefixes = [
    '::', '0:', '0000:', 'fe8', 'fe9', 'fea', 'feb', 'fc', 'fd', 'ff', '64:ff9b:', '2002:',
  ]

  has_prefix?(value, prefixes)
}

fn blocked_host?(host: String) -> Bool {
  let lowered = host.to_lower
  let name = if lowered.ends_with?('.') {
    lowered.slice(0, lowered.size - 1)
  } else {
    lowered
  }

  if name == 'localhost'
    or name.ends_with?('.localhost')
    or name.ends_with?('.local')
    or name.ends_with?('.internal')
    or name.ends_with?('.localdomain') {
    return true
  }

  if name.contains?(':') { return blocked_ipv6?(name) }

  match ipv4_octets(name) {
    case Some(octets) -> blocked_ipv4?(octets)
    case None -> {
      let labels = name.split('.').to_array

      match labels.opt(labels.size - 1) {
        case Some(last) -> starts_with_digit?(last)
        case None -> false
      }
    }
  }
}

fn parse_uri(text: String) -> Result[Uri, FetchError] {
  match Uri.parse(text) {
    case Ok(uri) -> Ok(uri)
    case Error(error) -> Error(FetchError.InvalidUrl("invalid url: ${error}"))
  }
}

fn target_host(uri: ref Uri) -> Result[String, FetchError] {
  let scheme = match uri.scheme {
    case Some(value) -> value.to_lower
    case None -> return Error(FetchError.InvalidUrl('missing url scheme'))
  }

  if scheme != 'http' and scheme != 'https' {
    return Error(FetchError.InvalidUrl("unsupported url scheme: ${scheme}"))
  }

  let host = match uri.host {
    case Some(value) -> value.to_lower
    case None -> return Error(FetchError.InvalidUrl('missing host'))
  }

  if host.empty? { return Error(FetchError.InvalidUrl('empty host')) }

  if blocked_host?(host.clone) {
    return Error(FetchError.Disallowed("host is not allowed: ${host}"))
  }

  Ok(host)
}

fn scheme_of(uri: ref Uri) -> String {
  match uri.scheme {
    case Some(value) -> value.to_lower
    case None -> 'http'
  }
}

fn origin(uri: ref Uri) -> String {
  let scheme = scheme_of(uri)
  let host = match uri.host {
    case Some(value) -> value.to_string
    case None -> ''
  }

  match uri.port {
    case Some(port) -> "${scheme}://${host}:${port}"
    case None -> "${scheme}://${host}"
  }
}

fn resolve_location(base: ref Uri, location: String) -> String {
  let value = location.trim
  let lowered = value.to_lower

  if lowered.starts_with?('http://') or lowered.starts_with?('https://') {
    return value
  }

  if value.starts_with?('//') { return scheme_of(base) + ':' + value }
  if value.starts_with?('/') { return origin(base) + value }
  if value.starts_with?('?') { return origin(base) + base.path.to_string + value }

  let segments = base.path.split('/').to_array
  let last = segments.size - 1
  let mut directory = ''
  let mut index = 0

  while index < last {
    match segments.opt(index) {
      case Some(part) -> directory = directory + part + '/'
      case None -> nil
    }

    index += 1
  }

  if directory.empty? { directory = '/' }

  origin(base) + directory + value
}

fn redirect_status?(code: Int) -> Bool {
  code == 301 or code == 302 or code == 303 or code == 307 or code == 308
}

fn retry_after_millis(headers: ref Map[String, String]) -> Option[Int] {
  match header_value(headers, 'retry-after') {
    case Some(raw) -> {
      match parse_int(raw.trim) {
        case Some(seconds) -> {
          if seconds >= 0 { Some(seconds * 1000) } else { None }
        }
        case None -> None
      }
    }
    case None -> None
  }
}

fn wait_time(requested: Int, backoff: Int) -> Int {
  let wanted = if requested > backoff { requested } else { backoff }

  if wanted > MAX_WAIT { MAX_WAIT } else { wanted }
}

fn retry_wait(error: ref FetchError, backoff: Int) -> Option[Int] {
  match error {
    case FetchError.Network(_) -> Some(backoff)
    case FetchError.Status(code, after) -> {
      if code == 429 or (code >= 500 and code <= 599) {
        match after {
          case Some(millis) -> Some(wait_time(millis, backoff))
          case None -> Some(backoff)
        }
      } else {
        None
      }
    }
    case _ -> None
  }
}

fn media_type(content_type: String) -> String {
  let parts = content_type.split(';').to_array

  match parts.opt(0) {
    case Some(value) -> value.trim.to_lower
    case None -> ''
  }
}

fn charset_of(content_type: String) -> Option[String] {
  let parts = content_type.split(';').to_array
  let mut index = 1

  while index < parts.size {
    match parts.opt(index) {
      case Some(part) -> {
        let trimmed = part.trim

        if trimmed.starts_with?('charset=') {
          return Some(trimmed.slice(8, trimmed.size - 8))
        }
      }
      case None -> nil
    }

    index += 1
  }

  None
}

fn charset_supported?(charset: String) -> Bool {
  charset.contains?('utf-8') or charset.contains?('utf8') or charset.contains?('us-ascii')
}

type pub Fetcher {
  let @client: Client
  let @robots: RobotsCache
  let @agent: String

  fn pub static new -> Fetcher {
    let client = Client.new

    client.user_agent = USER_AGENT
    client.max_redirects = 0
    client.timeout_after = Duration.from_secs(30)

    Fetcher(client: client, robots: RobotsCache.new, agent: USER_AGENT)
  }

  fn pub mut fetch(url: String) -> Result[FetchResponse, FetchError] {
    let mut attempts = 0
    let mut backoff = 1000

    loop {
      attempts += 1

      match fetch_once(url.clone) {
        case Ok(response) -> return Ok(response)
        case Error(error) -> {
          match retry_wait(error, backoff) {
            case Some(millis) -> {
              if attempts >= MAX_ATTEMPTS { return Error(error) }

              sleep(Duration.from_millis(millis))

              backoff = if backoff * 2 > MAX_BACKOFF { MAX_BACKOFF } else { backoff * 2 }
            }
            case None -> return Error(error)
          }
        }
      }
    }
  }

  fn mut fetch_once(url: String) -> Result[FetchResponse, FetchError] {
    let mut current = url
    let mut hops = 0

    loop {
      let checked = match parse_uri(current.clone) {
        case Ok(value) -> value
        case Error(error) -> return Error(error)
      }

      let host = match target_host(checked) {
        case Ok(value) -> value
        case Error(error) -> return Error(error)
      }

      match @robots.allowed(current.clone, @agent.clone) {
        case RobotsDecision.Allow -> nil
        case RobotsDecision.Disallow -> {
          return Error(FetchError.Disallowed("robots.txt disallows ${current}"))
        }
      }

      let target = match parse_uri(current.clone) {
        case Ok(value) -> value
        case Error(error) -> return Error(error)
      }

      let response = match @client
        .get(target)
        .header('Accept', ACCEPT)
        .header('Accept-Encoding', 'identity')
        .send {
        case Ok(value) -> value
        case Error(error) -> {
          return Error(FetchError.Network("request to ${current} failed: ${error}"))
        }
      }

      let code = response.status.to_int
      let headers = header_map(response.headers)

      if redirect_status?(code) {
        hops += 1

        if hops > MAX_REDIRECTS {
          return Error(FetchError.Redirect("more than ${MAX_REDIRECTS} redirects for ${url}"))
        }

        let location = match header_value(headers, 'location') {
          case Some(value) -> value
          case None -> {
            return Error(FetchError.Redirect("status ${code} without location header from ${current}"))
          }
        }

        let base = match parse_uri(current.clone) {
          case Ok(value) -> value
          case Error(error) -> return Error(error)
        }

        current = resolve_location(base, location)

        next
      }

      if code < 200 or code > 299 {
        return Error(FetchError.Status(code, retry_after_millis(headers)))
      }

      let content_type = match header_value(headers, 'content-type') {
        case Some(value) -> value.to_lower
        case None -> ''
      }

      let media = media_type(content_type.clone)

      if media != 'text/html' and media != 'application/xhtml+xml' {
        return Error(FetchError.NotHtml("unsupported content-type: ${content_type}"))
      }

      match charset_of(content_type) {
        case Some(charset) -> {
          if charset_supported?(charset.clone) == false {
            return Error(FetchError.Encoding("unsupported charset: ${charset}"))
          }
        }
        case None -> nil
      }

      match header_value(headers, 'content-encoding') {
        case Some(value) -> {
          let encoding = value.trim.to_lower

          if encoding.empty? == false and encoding != 'identity' {
            return Error(FetchError.Encoding("unsupported content-encoding: ${encoding}"))
          }
        }
        case None -> nil
      }

      match header_value(headers, 'content-length') {
        case Some(raw) -> {
          match parse_int(raw.trim) {
            case Some(length) -> {
              if length < 0 {
                return Error(FetchError.Network("invalid content-length: ${raw}"))
              }

              if length > MAX_BODY {
                return Error(FetchError.TooLarge("content-length ${length} exceeds ${MAX_BODY} bytes"))
              }
            }
            case None -> {
              return Error(FetchError.Network("invalid content-length: ${raw}"))
            }
          }
        }
        case None -> nil
      }

      let bytes = ByteArray.new

      loop {
        match response.body.read(into: bytes, size: MAX_CHUNK) {
          case Ok(0) -> break
          case Ok(_) -> {
            if bytes.size > MAX_BODY {
              return Error(FetchError.TooLarge("body of ${current} exceeds ${MAX_BODY} bytes"))
            }
          }
          case Error(error) -> {
            return Error(FetchError.Network("failed to read body of ${current}: ${error}"))
          }
        }
      }

      let text = bytes.into_string

      return Ok(
        FetchResponse(
          status: code,
          final_url: current,
          domain: host,
          headers: headers,
          body: text,
        ),
      )
    }
  }
}
