///|
/// 工作进程每输出一行就完成一个订阅源。各请求独立完成，按原始订阅地址关联结果。
#derive(ToJson, FromJson, Debug)
pub(all) enum Reply {
  Fetched(String, Array[@feed.Post])
  Failed(String, String)
}

///|
priv suberror FetchError {
  RequestFailed(String)
}

///|
const MAX_BYTES : Int32 = 16 * 1024 * 1024

///|
fn web_url(text : String, base? : @url.Url) -> @url.Url? {
  guard !text.is_blank() && !text.iter().any(c => c < ' ' || c == '\u{7F}') else {
    return None
  }
  guard @url.try_parse(text, base?) is Some(url) &&
    url.scheme is ("http" | "https") &&
    url.host is Some(_) &&
    url.username.is_empty() &&
    url.password.is_empty() else {
    return None
  }
  Some(url)
}

///|
/// 把不可信的文章链接交给桌面程序前先校验。
pub fn article_url(text : String) -> String? {
  web_url(text).map(u => u.href())
}

///|
/// 规范化订阅地址，去除 HTTP 请求不会发送的片段。
pub fn subscription_url(text : String) -> String? {
  guard text.has_prefix("https://") || text.has_prefix("http://") else {
    return None
  }
  guard web_url(text) is Some(url) else { return None }
  url.set_hash("")
  Some(url.href())
}

///|
fn bypass_proxy(url : @url.Url, exclusions : String) -> Bool {
  let host = url.hostname()
  if host is ("localhost" | "[::1]") ||
    (url.host is Some(IPv4(_)) && host.has_prefix("127.")) {
    return true
  }
  for item in exclusions.split(",") {
    let rule = item
      .trim()
      .to_owned()
      .to_lower()
      .trim_start(chars=".")
      .to_owned()
    if rule == "*" ||
      host == rule ||
      url.host() == rule ||
      (!rule.is_empty() && host.has_suffix("." + rule)) {
      return true
    }
  }
  false
}

///|
fn proxy_option(key : String) -> String {
  @env.get_env_var(key).unwrap_or_else(() => {
    @env.get_env_var(key.to_upper()).unwrap_or("")
  })
}

///|
fn proxy_for(url : @url.Url) -> @http.Proxy? {
  let key = if url.scheme == "https" { "https_proxy" } else { "http_proxy" }
  let proxy = proxy_option(key)
  if proxy.is_blank() || bypass_proxy(url, proxy_option("no_proxy")) {
    return None
  }
  Some(@http.Proxy(proxy))
}

///|
fn network_message(error : Error) -> String {
  match error {
    @io.ReaderError::TransportError(cause, ..)
    | @io.WriterError::TransportError(cause, ..) => network_message(cause)
    @io.UnexpectedEof => "The server closed the connection early."
    @http.ProxyError(response) => "Proxy returned HTTP \{response.code}."
    @http.BadMessage => "The server returned an invalid HTTP response."
    _ => error.to_string()
  }
}

///|
async fn download(url : @url.Url, remaining : Int32) -> Array[@feed.Post] {
  let address = url.href()
  let proxy = proxy_for(url)
  let (response, body) = @http.get_stream(address, proxy?, headers={
    "User-Agent": "GPUI-RSS/0.1 (MoonBit)",
    "Accept": "application/atom+xml, application/rss+xml, application/feed+json, application/xml, application/json, */*;q=0.1",
  })
  defer body.close()
  let code = response.code
  if code is (301 | 302 | 303 | 307 | 308) {
    guard remaining > 0 else { raise RequestFailed("Too many redirects.") }
    guard response.headers.get("Location") is Some(target) &&
      web_url(target, base=url) is Some(next) else {
      raise RequestFailed("Invalid redirect address.")
    }
    if url.scheme == "https" && next.scheme == "http" {
      raise RequestFailed("Refused an insecure redirect.")
    }
    next.set_hash("")
    body.close()
    return download(next, remaining - 1)
  }
  guard code >= 200 && code < 300 else {
    raise RequestFailed("HTTP \{code} \{response.reason}")
  }
  // 限制解码后分块的总大小，同时约束 gzip 的解压体积。
  let buffer = Buffer()
  while body.read() is Some(chunk) {
    guard chunk.length() <= MAX_BYTES - buffer.length() else {
      raise RequestFailed("Feed exceeds 16 MiB.")
    }
    buffer.write_bytesview(chunk)
  }
  @feed.parse(buffer.to_bytes(), source_url=address)
}

///|
async fn fetch(url : String) -> Reply {
  guard web_url(url) is Some(parsed) else {
    return Failed(url, "Invalid feed address.")
  }
  parsed.set_hash("")
  let result = @async.with_timeout_opt(20000, () => download(parsed, 6)) catch {
    RequestFailed(reason) | @feed.InvalidFeed(reason) =>
      return Failed(url, reason)
    error => return Failed(url, network_message(error))
  }
  match result {
    Some(posts) => Fetched(url, posts)
    None => Failed(url, "Request timed out after 20 seconds.")
  }
}

///|
/// 使用同一可执行文件的后台模式，让异步网络与解析独立于 Moonbow 窗口循环。
/// 通过标准输入传递订阅地址，避免令牌出现在进程参数中。
pub async fn fetch_feeds() -> Unit {
  let input = @utf8.decode(@stdio.stdin.read_all())
  let urls : Array[String] = @json.from_json(@json.parse(input))
  let output = @async.Mutex()
  let requests : Array[async () -> Unit] = urls.map(url => {
    async fn() {
      let reply = fetch(url)
      output.acquire()
      defer output.release()
      @stdio.stdout.write(@utf8.encode(Json(reply).stringify() + "\n"))
    }
  })
  @async.all(requests, max_concurrency=6) |> ignore
}
