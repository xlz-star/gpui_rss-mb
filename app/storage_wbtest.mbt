///|
fn articles(input : String) -> Array[@feed.Post] raise {
  @feed.parse_string(
    "<rss version='2.0'><channel>" + input + "</channel></rss>",
  )
}

///|
async test "source, post and read timestamps survive refresh and reopening" {
  let dir = @async_fs.tmpdir(prefix="rss-store")
  defer @async_fs.remove(dir, recursive=true)
  let path = dir + "/child/library.json"
  let db = Library::open(path)
  db.add("  North  ", "  https://EXAMPLE.org/news  ")
  let repeated = try {
    db.add("South", "https://example.org/news/")
    false
  } catch {
    CannotSave(_) => true
    e => raise e
  }
  assert_true(repeated)
  db.add("Other", "https://example.org/other")
  let old = articles("<item><guid>42</guid><title>Old</title></item>")
  db.sources[0].replace_posts(old)
  db.sources[1].replace_posts(old)
  db.mark_read(db.sources[0].posts[0])
  let seen = Library::open(path).sources[0].posts[0].read_at
  assert_true(seen is Some(_))
  db.sources[0].replace_posts(
    articles(
      "<item><guid>42</guid><title>Changed</title></item><item><guid>43</guid><title>Later</title><pubDate>Sat, 7 Jun 2025 09:00:00 GMT</pubDate></item>",
    ),
  )
  db.save()
  let reopened = Library::open(path)
  let rows = reopened.rows()
  assert_eq(rows[0].meta, "North · 7 Jun 2025")
  assert_eq(rows[0].article.read_at, None)
  assert_eq(rows[1].article.post.title, "Changed")
  assert_eq(rows[1].article.read_at, seen)
  assert_eq(rows[2].article.read_at, None)
  db.delete("https://example.org/news")
  assert_eq(Library::open(path).sources.map(s => s.name), ["Other"])
}

///|
async test "read, delete and add roll back on failed replacement and corrupt data survives opening" {
  let dir = @async_fs.tmpdir(prefix="rss-rollback")
  defer @async_fs.remove(dir, recursive=true)
  let path = dir + "/db.json"
  let db = Library::open(path)
  db.add("Saved", "https://example.org/news")
  let source = db.sources[0]
  source.replace_posts(articles("<item><title>Cached</title></item>"))
  @async_fs.write_text(path, "{broken")
  let valid = try {
    Library::open(path) |> ignore
    true
  } catch {
    _ => false
  }
  assert_false(valid)
  assert_eq(@async_fs.read_text(path), "{broken")
  @async_fs.remove(path)
  @async_fs.mkdir(path)
  let article = source.posts[0]
  let saved = try {
    db.mark_read(article)
    true
  } catch {
    CannotSave(_) => false
    e => raise e
  }
  assert_false(saved)
  assert_eq(article.read_at, None)
  let removed = try {
    db.delete(source.url)
    true
  } catch {
    CannotSave(_) => false
    e => raise e
  }
  assert_false(removed)
  let added = try {
    db.add("Extra", "https://extra.org/news")
    true
  } catch {
    CannotSave(_) => false
    e => raise e
  }
  assert_false(added)
  assert_eq(db.sources.map(s => s.name), ["Saved"])
  assert_eq(@async_fs.readdir(dir), ["db.json"])
}

///|
async test "open legacy sources without a post cache and keep previously read posts" {
  let dir = @async_fs.tmpdir(prefix="rss-legacy")
  defer @async_fs.remove(dir, recursive=true)
  let path = dir + "/legacy.json"
  let json =
    #|[
    #| {"name":"早报","url":"https://today.example/rss","created_at":"2024-12-24T05:30:45Z","updated_at":"2024-12-24T05:30:45Z"},
    #| {"name":"Sky","url":"https://sky.example/rss","created_at":"2024-12-24T05:30:45Z","updated_at":"2024-12-25T05:30:45Z",
    #|  "posts":[{"id":"sky-1","title":"Eclipse","published_at":null,"summary":null,"link":null,"author":null,"read_at":"2024-12-26T05:30:45Z"}]}
    #|]
  @async_fs.write_text(path, json)
  let library = Library::open(path)
  assert_true(library.sources[0].posts.is_empty())
  library.sources[1].replace_posts(
    articles("<item><guid>sky-1</guid><title>Eclipse tonight</title></item>"),
  )
  library.save()
  let written = @json.parse(@async_fs.read_text(path))
  assert_true(
    written
    is Array(
      [
        _,
        {
          "posts": Array([{ "read_at": String("2024-12-26T05:30:45Z"), .. }]),
          ..
        },
      ],
    ),
  )
  let saved = Library::open(path)
  assert_eq(saved.sources[0].name, "早报")
  assert_eq(saved.sources[1].posts[0].read_at, Some("2024-12-26T05:30:45Z"))
}
