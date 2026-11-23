import std.net.http.client (Client)
import std.net.http (Request)
import std.json (to_json)
import std.collections.hash_map (HashMap)

type StorageClient {
  base_url: String
  client: Client
}

fn json_map(m: HashMap[String, String]) -> HashMap[String, String] {
  m
}

impl StorageClient {
  fn new(base_url: String) -> StorageClient {
    StorageClient { base_url: base_url, client: Client.new() }
  }

  fn store_document(self, url: String, content: String, metadata: HashMap[String, String], links: Array[String]) {
    let payload = {
      "url": url,
      "content": content,
      "metadata": metadata,
      "links": links
    }
    let body = to_json(payload)
    let mut req = Request.post(self.base_url + "/store")
    req.headers.set("content-type", "application/json")
    req.body_string(body)
    req.timeout_millis = 5000
    let _ = self.client.send(req)
  }
}