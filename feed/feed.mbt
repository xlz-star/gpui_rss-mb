///|
/// 订阅条目按文档顺序排列，日期统一为 RFC 3339 UTC。标识仅在当前订阅内有效，重排后保持不变。
#derive(ToJson, FromJson, Eq, Debug)
pub(all) struct Post {
  id : String
  title : String
  link : String?
  summary : String?
  author : String?
  published_at : String?
}

///|
#derive(Debug)
pub(all) suberror ParseError {
  InvalidFeed(String)
}

///|
/// 解析 RSS（含 RDF）、Atom 订阅或条目及 JSON Feed。用重定向后的最终地址解析相对链接，无需网络或文件访问。
pub fn parse(
  bytes : BytesView,
  source_url? : String,
) -> Array[Post] raise ParseError {
  let input = try {
    match bytes {
      [0xFF, 0xFE, ..] => @utf16.decode(bytes[2:], endianness=Little)
      [0xFE, 0xFF, ..] => @utf16.decode(bytes[2:], endianness=Big)
      _ => @utf8.decode(bytes)
    }
  } catch {
    _ => raise InvalidFeed("The document is not valid UTF-8 or UTF-16.")
  }
  parse_string(input, source_url?)
}

///|
/// 解析已解码的文本。日期缺失或格式错误时保留空值。
pub fn parse_string(
  input : String,
  source_url? : String,
) -> Array[Post] raise ParseError {
  let xml = input.trim_start(chars="\u{FEFF} \t\r\n").has_prefix("<")
  if xml {
    let rss = parse_rss(input, source_url)
    if rss is Some(posts) {
      return posts
    }
  }
  let document = match source_url {
    Some(url) => @feedlens.parse_document_with_source(input, url)
    None => @feedlens.parse_document(input)
  }
  match document {
    Ok(FeedDocument(feed)) => feed.entries.map(from_entry)
    Ok(AtomEntryDocument(entry, _)) => [from_entry(entry)]
    Err(error) =>
      raise InvalidFeed(
        match error {
          UnsupportedRoot(name, _) => "Unexpected XML element <\{name}>."
          InvalidXml(_, line, col) => "Invalid XML at \{line}:\{col}."
          InvalidJson(_, line, col) => "Invalid JSON at \{line}:\{col}."
          InvalidJsonFeed(reason) | InvalidAtomStructure(reason) => reason
          UnsupportedJsonFeedVersion(_) => "Unsupported JSON Feed version."
          InvalidSourceUrl(_) => "Invalid feed address."
          _ => "Invalid feed document."
        },
      )
  }
}

///|
fn from_entry(entry : @feedlens.Entry) -> Post {
  let author = match entry.authors {
    [first, ..] => prefer(first.name, first.email)
    _ => None
  }
  let published = match date_utc(entry.published_at) {
    None => date_utc(entry.updated_at)
    valid => valid
  }
  make_post(
    entry.identifier,
    entry.title,
    prefer(entry.link, entry.external_url),
    prefer(entry.description, entry.content),
    author,
    published,
  )
}

///|
fn prefer(first : String?, second : String?) -> String? {
  if first is Some(_) {
    first
  } else {
    second
  }
}

///|
fn make_post(
  identifier : String?,
  title : String?,
  link : String?,
  summary : String?,
  author : String?,
  published_at : String?,
) -> Post {
  let title = title.unwrap_or("")
  let id = prefer(identifier, link).unwrap_or_else(() => {
    // 新文章可能插入列表头部，不能用位置作为标识。
    let fields = Json([Some(title), summary, author, published_at]).stringify()
    "urn:sha256:" +
    @crypto.bytes_to_hex_string(@crypto.sha256(@utf8.encode(fields)))
  })
  { id, title, link, summary, author, published_at, }
}
