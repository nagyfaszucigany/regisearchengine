import std.net.tcp (TcpStream)
import std.net.address (Address)
import std.time (sleep, monotonic_millis)
import std.sync.channel (Channel)
import std.sync.atomic (AtomicBool)
import std.json (encode)

type MetricsSink {
  host: String
  port: Int
  channel: Channel[String]
  running: AtomicBool
}

impl MetricsSink {
  fn new(host: String, port: Int) -> MetricsSink {
    MetricsSink {
      host: host,
      port: port,
      channel: Channel[String].new(65536),
      running: AtomicBool.new(true)
    }
  }

  fn sender(self) -> Channel[String] {
    self.channel
  }

  fn stop(self) {
    self.running.store(false)
  }

  fn connect(self) -> Result[TcpStream, String] {
    match Address.parse(self.host + ":" + self.port.to_string()) {
      case Result/Ok:
        TcpStream.connect(Address.parse(self.host + ":" + self.port.to_string()).unwrap()).map_err(fn (e) { e.to_string() })
      case Result/Err:
        Result/Err { error: "bad_address" }
    }
  }

  fn run(self) {
    let mut stream_opt = Option[TcpStream].None
    let mut last_connect = 0
    loop {
      if self.running.load() == false {
        break
      }

      if stream_opt.is_none() {
        let now = monotonic_millis()
        if now - last_connect > 1000 {
          last_connect = now
          match self.connect() {
            case Result/Ok:
              stream_opt = Option/Some { value: self.connect().unwrap() }
            case Result/Err:
              sleep(500)
          }
        } else {
          sleep(50)
        }
      }

      match self.channel.try_recv() {
        case Option/Some:
          let line = self.channel.try_recv().unwrap()
          if stream_opt.is_some() {
            match stream_opt.unwrap().write(line + "\n") {
              case Result/Ok:
                nil
              case Result/Err:
                stream_opt = Option[TcpStream].None
            }
          }
        case Option/None:
          sleep(20)
      }
    }

    if stream_opt.is_some() {
      stream_opt.unwrap().close()
    }
  }
}
