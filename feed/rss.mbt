///|
const RDF_NS = "http://www.w3.org/1999/02/22-rdf-syntax-ns#"

///|
fn rss_name(name : @xml.XmlName) -> Bool {
  match name.namespace_uri {
    None
    | Some("http://purl.org/rss/1.0/")
    | Some("http://my.netscape.com/rdf/simple/0.9/") => true
    _ => false
  }
}

///|
fn attribute(el : @xml.NamespaceElement, key : String, ns? : String) -> String? {
  for attr in el.attributes {
    if attr.name.local_name == key && attr.name.namespace_uri == ns {
      return Some(attr.value.trim().to_owned())
    }
  }
  None
}

///|
fn rss_field(name : @xml.XmlName) -> String? {
  if rss_name(name) {
    match name.local_name {
      "guid" | "title" | "link" | "description" | "author" | "pubDate" =>
        Some(name.local_name)
      _ => None
    }
  } else {
    match (name.namespace_uri, name.local_name) {
      (Some("http://purl.org/dc/elements/1.1/"), "creator") => Some("author")
      (Some("http://purl.org/dc/elements/1.1/"), "date") => Some("date")
      (Some("http://purl.org/rss/1.0/modules/content/"), "encoded") =>
        Some("content")
      _ => None
    }
  }
}

///|
fn rss_post(fields : Map[String, String], permalink : Bool) -> Post {
  let id = prefer(fields.get("guid"), fields.get("about"))
  let link = match fields.get("link") {
    Some(link) => Some(link)
    None if permalink =>
      id.filter(s => s.has_prefix("https://") || s.has_prefix("http://"))
    _ => None
  }
  let date = match date_utc(fields.get("pubDate")) {
    None => date_utc(fields.get("date"))
    found => found
  }
  make_post(
    id,
    fields.get("title"),
    link,
    prefer(fields.get("description"), fields.get("content")),
    fields.get("author"),
    date,
  )
}

///|
/// RSS 0.90 和 1.0 的条目与频道同级，0.91 至 0.94 和 2.0 则位于频道内。
/// 跟踪元素深度，避免扩展或嵌套 XML 覆盖条目。遇到非 RSS 根节点时返回 None，交给 Atom 解析器。
fn parse_rss(
  input : String,
  source_url : String?,
) -> Array[Post]? raise ParseError {
  let reader = @xml.NamespaceReader::from_string(input)
  let posts = []
  let fields : Map[String, String] = Map([])
  let bases : Array[@url.Url?] = [source_url.bind(s => @url.try_parse(s))]
  let text = StringBuilder()
  let mut rdf = false
  let mut found_channel = false
  let mut in_channel = false
  let mut item_depth = 0
  let mut field = None
  let mut permalink = true
  while true {
    let event = reader.read_event() catch {
      err => raise InvalidFeed(err.to_string())
    }
    let depth = bases.length() - 1
    match event.kind {
      Start(el) | Empty(el) => {
        let tag = el.name.local_name
        let ns = el.name.namespace_uri
        let parent = bases[depth]
        let base = match
          attribute(el, "base", ns="http://www.w3.org/XML/1998/namespace") {
          Some(uri) => @url.try_parse(uri, base?=parent)
          None => parent
        }
        if depth == 0 {
          rdf = tag == "RDF" && ns == Some(RDF_NS)
          if !rdf {
            guard tag == "rss" && ns is None else { return None }
            match attribute(el, "version") {
              None
              | Some("0.9" | "0.90" | "0.91" | "0.92" | "0.93" | "0.94" | "2.0") =>
                ()
              Some(version) =>
                raise InvalidFeed("Unsupported RSS version \{version}.")
            }
          }
        } else if depth == 1 && tag == "channel" && rss_name(el.name) {
          if found_channel {
            raise InvalidFeed("Multiple RSS channels.")
          }
          found_channel = true
          in_channel = event.kind is Start(_)
        } else if ((rdf && depth == 1) || (!rdf && in_channel && depth == 2)) &&
          tag == "item" &&
          rss_name(el.name) {
          fields.clear()
          if attribute(el, "about", ns=RDF_NS) is Some(about) &&
            !about.is_empty() {
            fields["about"] = about
          }
          permalink = true
          if event.kind is Start(_) {
            item_depth = depth + 1
          }
        } else if item_depth > 0 &&
          depth == item_depth &&
          event.kind is Start(_) {
          field = rss_field(el.name)
          if field == Some("guid") {
            permalink = attribute(el, "isPermaLink").map(s => s.to_lower()) !=
              Some("false")
          }
          text.reset()
        }
        if event.kind is Start(_) {
          bases.push(base)
        }
      }
      Text(s) | CData(s) => if field is Some(_) { text.write_string(s) }
      End(_) => {
        let base = bases.pop().unwrap()
        if item_depth > 0 && depth == item_depth + 1 {
          if field is Some(key) && !fields.contains(key) {
            let value = text.to_string().trim().to_owned()
            if !value.is_empty() {
              fields[key] = if key == "link" && base is Some(base) {
                @url.try_parse(value, base~).map_or(value, u => u.href())
              } else {
                value
              }
            }
          }
          field = None
        } else if depth == item_depth {
          if !fields.is_empty() {
            posts.push(rss_post(fields, permalink))
          }
          item_depth = 0
        } else if depth == 2 {
          in_channel = false
        }
      }
      Eof => break
      _ => ()
    }
  }
  guard found_channel else { raise InvalidFeed("Missing RSS channel.") }
  Some(posts)
}
