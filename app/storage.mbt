// JSON 布局沿用 Bobby Mannino 的 GPUI RSS 400cd7ba。MoonBit 版单独保存，避免覆盖原版数据。

///|
#derive(ToJson, FromJson)
priv struct Source {
  name : String
  url : String
  created_at : String
  mut updated_at : String
  mut posts : Array[Article]
}

///|
priv struct Article {
  post : @feed.Post
  mut read_at : String?
}

///|
impl ToJson for Article with fn to_json(self) {
  let value = Json(self.post)
  if value is Object(fields) {
    fields["read_at"] = self.read_at.map_or(Json::null(), Json::string)
  }
  value
}

///|
impl FromJson for Article with fn from_json(value, path) {
  // Serde 将缺失的可选字符串写成 null，MoonBit 派生解码器则期望省略键。此处可以直接修改解析结果。
  if value is Object(fields) {
    fields.retain((_, v) => !(v is Null))
  }
  let post = @json.from_json(value, path~)
  let read_at = match value {
    { "read_at": raw, .. } =>
      Some(@json.from_json(raw, path=path.add_key("read_at")))
    _ => None
  }
  Article::{ post, read_at, }
}

///|
priv struct Library {
  path : String
  sources : Array[Source]
}

///|
priv suberror LibraryError {
  CannotSave(String)
}

///|
fn now_utc() -> String {
  let ms = @env.now().reinterpret_as_int64()
  @moondate.Moment::of_epoch(
    ms / 1000L,
    nano=(ms % 1000L).to_int() * 1000000,
    zone=Utc,
  ).isoformat()
}

///|
fn database_path() -> String raise {
  if @env.get_env_var("GPUI_RSS_DB") is Some(path) && !path.is_blank() {
    return path
  }
  let home = @env.get_env_var("HOME")
  let root = match @async.platform {
    MacOS => home.map(s => s + "/Library/Application Support")
    Windows => @env.get_env_var("APPDATA")
    _ =>
      match @env.get_env_var("XDG_DATA_HOME") {
        Some(dir) if dir.has_prefix("/") => Some(dir)
        _ => home.map(s => s + "/.local/share")
      }
  }
  guard root is Some(dir) && !dir.is_empty() else {
    fail("Cannot find your data folder.")
  }
  dir + "/gpui-rss-moonbit/db.json"
}

///|
fn Library::open(path : String) -> Library raise {
  if !@fs.path_exists(path) {
    return { path, sources: [], }
  }
  let text = @utf8.decode(@fs.read_file(path))
  let value = @json.parse(text, reject_duplicate_keys=true)
  // 早期数据库可能没有文章缓存。
  if value is Array(items) {
    for item in items {
      if item is Object(fields) && !fields.contains("posts") {
        fields["posts"] = Json::array([])
      }
    }
  }
  let sources : Array[Source] = @json.from_json(value)
  let urls : Map[String, Bool] = Map([])
  for source in sources {
    if source.name.is_blank() ||
      @transport.subscription_url(source.url) is None ||
      urls.contains(source.url) {
      fail("Invalid or duplicated subscription.")
    }
    urls[source.url] = true
  }
  { path, sources, }
}

///|
fn ensure_parent(path : @path.Path) -> Unit raise {
  let parent = path.dirname()
  if parent == path || @fs.path_exists(parent.to_string()) {
    return
  }
  ensure_parent(parent)
  @fs.create_dir(parent.to_string())
}

///|
#borrow(from, to)
extern "C" fn replace_file(from : Bytes, to : Bytes) -> Int32 = "rss_replace_file"

///|
fn Library::save(self : Library) -> Unit raise {
  ensure_parent(@path.Path(self.path))
  let suffix = @env.rand(12).unwrap_or_error(
    CannotSave("Cannot create a private temporary file."),
  )
  let temporary = self.path + "." + @crypto.bytes_to_hex_string(suffix) + ".tmp"
  let content = @utf8.encode(Json(self.sources).stringify())
  {
    let file = @fs.create(temporary, allow_existing=false, permission=0o600)
    errdefer @fs.remove_file(temporary)
    defer file.close()
    file.write(content)
  }
  let result = replace_file(
    @utf8.encode(temporary + "\u{0}"),
    @utf8.encode(self.path + "\u{0}"),
  )
  if result != 0 {
    @fs.remove_file(temporary)
    raise CannotSave("Could not replace \{self.path} (OS error \{result}).")
  }
}

///|
fn Library::add(self : Library, name : String, url : String) -> Unit raise {
  let name = name.trim().to_owned()
  if name.is_empty() {
    raise CannotSave("Give the source a name.")
  }
  guard @transport.subscription_url(url.trim().to_owned()) is Some(url) else {
    raise CannotSave("Enter a valid http:// or https:// feed URL.")
  }
  let key = url.trim_end(chars="/")
  for other in self.sources {
    if @transport.subscription_url(other.url)
      .unwrap_or(other.url)
      .trim_end(chars="/") ==
      key {
      raise CannotSave("“\{other.name}” already uses this URL.")
    }
  }
  let now = now_utc()
  self.sources.push({ name, url, created_at: now, updated_at: now, posts: [], })
  errdefer self.sources.pop() |> ignore
  self.save()
}

///|
fn Library::delete(self : Library, url : String) -> Unit raise {
  guard self.sources.search_by(s => s.url == url) is Some(i) else { return }
  let removed = self.sources.remove(i)
  errdefer self.sources.insert(i, removed)
  self.save()
}

///|
fn Library::mark_read(self : Library, article : Article) -> Unit raise {
  if article.read_at is Some(_) {
    return
  }
  article.read_at = Some(now_utc())
  errdefer {
    article.read_at = None
  }
  self.save()
}

///|
fn Source::replace_posts(self : Source, posts : Array[@feed.Post]) -> Unit {
  let read : Map[String, String] = Map([])
  for item in self.posts {
    if item.read_at is Some(when) {
      read[item.post.id] = when
    }
  }
  self.posts = posts.map(post => Article::{ post, read_at: read.get(post.id), })
  self.updated_at = now_utc()
}

///|
priv struct Row {
  article : Article
  meta : String
  time : (Int64, Int32)?
  order : Int32
}

///|
fn Library::rows(self : Library) -> Array[Row] {
  let rows : Array[Row] = []
  for source in self.sources {
    for article in source.posts {
      let date = article.post.published_at.bind(s => {
        let moment = @moondate.parse(s) catch { _ => return None }
        moment.astimezone(Utc)
      })
      let meta = date.map_or(source.name, m => {
        source.name + " · " + m.strftime("%-d %b %Y")
      })
      rows.push({
        article,
        meta,
        time: date.bind(m => m.instant()),
        order: rows.length(),
      })
    }
  }
  rows.sort_by((a, b) => {
    let result = b.time.compare(a.time)
    if result == 0 {
      a.order.compare(b.order)
    } else {
      result
    }
  })
  rows
}
