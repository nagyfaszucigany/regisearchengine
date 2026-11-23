import std.env (var, var_or)
import std.time (sleep, monotonic_millis)
import std.stdio (println)
import std.signal (trap_term, trap_int, Signal)
import std.sync.atomic (AtomicBool)
import std.sync.channel (Channel)
import url_frontier (UrlFrontier)
import dedup (Dedup)
import scheduler (Scheduler)
import fetcher (Fetcher)
import parser (Parser)
import storage_client (StorageClient)

type SearchConfig {
  num_workers: Int
  dragonfly_url: String
  modal_api_url: String
  kdb_host: String
  kdb_port: Int
  worker_id: Int
}

type MetricsEvent {
  Crawl { time_ms: Int, domain: String, response_time_ms: Float, status_code: Int, content_length: Int, worker_id: Int }
  Health { time_ms: Int, active_workers: Int, queue_size: Int, pages_total: Int, pages_per_sec: Float }
}

class async MetricsSink {
  let channel: Channel[MetricsEvent]
  let running: AtomicBool

  fn async new() -> MetricsSink {
    let ch = Channel[MetricsEvent].new(65536)
    let r = AtomicBool.new(true)
    MetricsSink { channel: ch, running: r }
  }

  fn stop(self) {
    self.running.store(false)
  }

  fn sender(self) -> Channel[MetricsEvent] {
    self.channel
  }

  fn async run(self) {
    let last = monotonic_millis()
    let pages_total = 0
    let pages_last_total = 0
    loop {
      if self.running.load() == false {
        break
      }
      let now = monotonic_millis()
      let mut drained = 0
      while drained < 4096 {
        match self.channel.try_recv() {
          case Option/Some:
            drained = drained + 1
          case Option/None:
            break
        }
      }
      sleep(200)
    }
  }
}

class async Worker {
  let id: Int
  let running: AtomicBool
  let frontier: UrlFrontier
  let dedup: Dedup
  let scheduler: Scheduler
  let fetcher: Fetcher
  let parser: Parser
  let storage: StorageClient
  let metrics: Channel[MetricsEvent]

  fn async new(
    id: Int,
    running: AtomicBool,
    frontier: UrlFrontier,
    dedup: Dedup,
    scheduler: Scheduler,
    fetcher: Fetcher,
    parser: Parser,
    storage: StorageClient,
    metrics: Channel[MetricsEvent]
  ) -> Worker {
    Worker {
      id: id,
      running: running,
      frontier: frontier,
      dedup: dedup,
      scheduler: scheduler,
      fetcher: fetcher,
      parser: parser,
      storage: storage,
      metrics: metrics
    }
  }

  fn async run(self) {
    loop {
      if self.running.load() == false {
        break
      }
      match self.scheduler.get_due_recrawls(256) {
        case Option/Some:
          let due = self.scheduler.get_due_recrawls(256).unwrap()
          if due.size() > 0 {
            self.frontier.add_urls(due)
          }
        case Option/None:
          nil
      }
      match self.frontier.pop_url() {
        case Option/Some:
          let url = self.frontier.pop_url().unwrap()
          let url_hash = self.dedup.hash_url(url)
          if self.dedup.seen_url(url_hash) {
            continue
          }
          let start = monotonic_millis()
          let fetched = self.fetcher.fetch(url)
          match fetched {
            case Result/Ok:
              let resp = fetched.unwrap()
              let status = resp.status
              let body = resp.body
              let domain = resp.domain
              let content_length = body.bytes().size()
              let parsed = self.parser.parse(url, body, resp.final_url, resp.headers)
              match parsed {
                case Result/Ok:
                  let doc = parsed.unwrap()
                  let content_hash = self.dedup.hash_content(doc.content)
                  if self.dedup.seen_content(content_hash) {
                    self.dedup.mark_crawled(url_hash, content_hash, false)
                    continue
                  }
                  self.dedup.mark_crawled(url_hash, content_hash, true)
                  self.storage.store_document(doc.url, doc.content, doc.metadata, doc.links)
                  self.frontier.add_urls(doc.links)
                  let freq = doc.change_frequency
                  self.scheduler.schedule_recrawl(doc.url, freq, doc.metadata)
                case Result/Err:
                  self.dedup.mark_failed(url_hash)
              }
              let end = monotonic_millis()
              let dt = end - start
              self.metrics.send(MetricsEvent/Crawl {
                time_ms: end,
                domain: domain,
                response_time_ms: dt.to_float(),
                status_code: status,
                content_length: content_length,
                worker_id: self.id
              })
            case Result/Err:
              self.dedup.mark_failed(url_hash)
          }
        case Option/None:
          sleep(10)
      }
    }
  }
}

fn parse_config() -> SearchConfig {
  let n = var_or("NUM_WORKERS", "100").to_int()
  let df = var("DRAGONFLY_URL").unwrap()
  let modal = var("MODAL_API_URL").unwrap()
  let kdb_host = var_or("KDB_HOST", "127.0.0.1")
  let kdb_port = var_or("KDB_PORT", "5001").to_int()
  let worker_id = var_or("WORKER_ID", "0").to_int()
  SearchConfig {
    num_workers: n,
    dragonfly_url: df,
    modal_api_url: modal,
    kdb_host: kdb_host,
    kdb_port: kdb_port,
    worker_id: worker_id
  }
}

fn seed_urls() -> Array[String] {
  [
    "https://en.wikipedia.org/",
    "https://arxiv.org/",
    "https://news.ycombinator.com/",
    "https://github.com/",
    "https://stackoverflow.com/",
    "https://www.bbc.com/",
    "https://www.cnn.com/",
    "https://www.reddit.com/",
    "https://www.nature.com/",
    "https://www.science.org/",
    "https://www.nytimes.com/",
    "https://www.theguardian.com/",
    "https://www.wired.com/",
    "https://www.theverge.com/"
  ]
}

class async Main {
  fn async main {
    let cfg = parse_config()
    let running = AtomicBool.new(true)

    trap_term(fn (s: Signal) { running.store(false) })
    trap_int(fn (s: Signal) { running.store(false) })

    let frontier = UrlFrontier.new(cfg.dragonfly_url)
    let dedup = Dedup.new(cfg.dragonfly_url)
    let scheduler = Scheduler.new(cfg.dragonfly_url)
    let fetcher = Fetcher.new()
    let parser = Parser.new()
    let storage = StorageClient.new(cfg.modal_api_url)

    frontier.add_urls(seed_urls())

    let metrics_sink = MetricsSink.new().await
    let metrics_ch = metrics_sink.sender()
    metrics_sink.run().spawn

    let mut workers = Array[Worker].new()
    let mut i = 1
    while i <= cfg.num_workers {
      let w = Worker.new(i, running, frontier, dedup, scheduler, fetcher, parser, storage, metrics_ch).await
      workers.push(w)
      i = i + 1
    }

    for w in workers {
      w.run().spawn
    }

    let mut last = monotonic_millis()
    let mut pages_total = 0
    loop {
      if running.load() == false {
        break
      }
      let now = monotonic_millis()
      let dt = now - last
      if dt >= 1000 {
        let qsize = frontier.size()
        let active = cfg.num_workers
        println("active_workers=#{active} queue_size=#{qsize}")
        last = now
      }
      sleep(100)
    }

    metrics_sink.stop()
    sleep(500)
  }
}