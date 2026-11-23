import std.net.uri (Uri)
import std.string (to_lower, trim, replace)
import std.collections.hash_map (HashMap)
import std.process (Command)
import std.json (parse, Value)
import std.unicode (normalize_nfkc)
import std.regex (Regex)

type ParsedDocument {
  url: String
  title: String
  content: String
  metadata: HashMap[String, String]
  links: Array[String]
  change_frequency: String
}

type ParseError {
  Failed { message: String }
}

type Parser { }

fn abs_url(base: String, href: String) -> Option[String] {
  if href == "" {
    return Option/None
  }
  if to_lower(href).starts_with("javascript:") || to_lower(href).starts_with("mailto:") || to_lower(href).starts_with("tel:") || to_lower(href).starts_with("data:") {
    return Option/None
  }
  if to_lower(href).starts_with("http://") || to_lower(href).starts_with("https://") {
    return Option/Some { value: href }
  }
  match Uri.parse(base) {
    case Result/Err:
      Option/None
    case Result/Ok:
      let u = Uri.parse(base).unwrap()
      match u.resolve(href) {
        case Result/Ok:
          let ru = u.resolve(href).unwrap()
          let mut nu = ru
          nu.fragment = Option/None
          Option/Some { value: nu.to_string() }
        case Result/Err:
          Option/None
      }
  }
}

fn normalize_query(url: String) -> String {
  match Uri.parse(url) {
    case Result/Err:
      url
    case Result/Ok:
      let u = Uri.parse(url).unwrap()
      let mut nu = u
      nu.query = nu.query.map(fn (q: String) {
        let parts = q.split("&")
        let sorted = parts.sort()
        sorted.join("&")
      })
      nu.to_string()
  }
}

fn clean_text(s: String) -> String {
  let x = normalize_nfkc(s)
  let y = replace(x, "\u00A0", " ")
  let z = Regex.new("\\s+").unwrap().replace_all(y, " ")
  trim(z)
}

fn best_frequency(url: String) -> String {
  let host = Uri.parse(url).unwrap().host.unwrap_or("")
  let d = to_lower(host)
  if d.ends_with("reddit.com") || d.contains("news.") || d.ends_with("cnn.com") || d.ends_with("bbc.com") {
    return "hourly"
  }
  if d.ends_with("wikipedia.org") {
    return "weekly"
  }
  if d.ends_with("arxiv.org") {
    return "daily"
  }
  "daily"
}

fn terra_extract(html: String, base_url: String) -> Result[Value, ParseError] {
  let mut cmd = Command.new("terra_html_extract")
  cmd.arg("--base")
  cmd.arg(base_url)
  cmd.stdin_string(html)
  cmd.stdout_capture(true)
  cmd.stderr_capture(true)
  let out = cmd.run()
  match out {
    case Result/Err:
      Result/Err { error: ParseError/Failed { message: "terra" } }
    case Result/Ok:
      let r = out.unwrap()
      if r.status != 0 {
        Result/Err { error: ParseError/Failed { message: "terra" } }
      } else {
        match parse(r.stdout) {
          case Result/Ok:
            Result/Ok { value: parse(r.stdout).unwrap() }
          case Result/Err:
            Result/Err { error: ParseError/Failed { message: "json" } }
        }
      }
  }
}

fn extract_title(meta: HashMap[String, String], fallback: String) -> String {
  match meta.get("title") {
    case Option/Some:
      meta.get("title").unwrap()
    case Option/None:
      fallback
  }
}

impl Parser {
  fn new() -> Parser {
    Parser { }
  }

  fn parse(self, url: String, html: String, final_url: String, headers: HashMap[String, String]) -> Result[ParsedDocument, ParseError] {
    let base = if final_url != "" { final_url } else { url }
    let v = terra_extract(html, base)
    match v {
      case Result/Err:
        return Result/Err { error: v.error() }
      case Result/Ok:
        let root = v.unwrap()
        let mut meta = HashMap[String, String].new()
        let mut links = Array[String].new()
        let mut title = ""
        let mut content = ""
        match root.get("title") {
          case Option/Some:
            title = root.get("title").unwrap().as_string().unwrap_or("")
          case Option/None:
            title = ""
        }
        match root.get("content") {
          case Option/Some:
            content = root.get("content").unwrap().as_string().unwrap_or("")
          case Option/None:
            content = ""
        }
        match root.get("metadata") {
          case Option/Some:
            let mv = root.get("metadata").unwrap()
            for kv in mv.as_object().unwrap_or([]) {
              meta.insert(kv.key, kv.value.as_string().unwrap_or(""))
            }
          case Option/None:
            nil
        }
        match root.get("links") {
          case Option/Some:
            let lv = root.get("links").unwrap()
            for item in lv.as_array().unwrap_or([]) {
              let href = item.as_string().unwrap_or("")
              match abs_url(base, href) {
                case Option/Some:
                  let au = abs_url(base, href).unwrap()
                  links.push(normalize_query(au))
                case Option/None:
                  nil
              }
            }
          case Option/None:
            nil
        }
        let cleaned = clean_text(content)
        if cleaned.size() < 50 {
          return Result/Err { error: ParseError/Failed { message: "empty" } }
        }
        meta.insert("url", base)
        meta.insert("content_type", headers.get("content-type").unwrap_or(""))
        meta.insert("fetched_at_ms", unix_millis().to_string())
        Result/Ok {
          value: ParsedDocument {
            url: base,
            title: clean_text(title),
            content: cleaned,
            metadata: meta,
            links: links,
            change_frequency: best_frequency(base)
          }
        }
    }
  }
}