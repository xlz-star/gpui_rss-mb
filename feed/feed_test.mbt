///|
test "RSS preserves document order, metadata, scoped base, encoded text and stable IDs" {
  let input =
    #|<?xml version="1.0"?>
    #|<rss version="2.0" xmlns:by="http://purl.org/dc/elements/1.1/"><channel>
    #| <item xml:base="../posts/"><guid isPermaLink="false">k</guid><title>Apples &amp; <![CDATA[pears]]></title><link>1</link>
    #| <by:creator>Cam</by:creator><description>Summary</description><pubDate>Sat, 7 Jun 2025 01:00:00 +0200</pubDate></item>
    #| <item><title>No ID</title></item>
    #| <item><title>Another</title><pubDate>invalid</pubDate></item>
    #|</channel></rss>
  let posts = @feed.parse_string(
    input,
    source_url="https://garden.example/feed/data.xml",
  )
  assert_eq(posts.length(), 3)
  assert_eq(posts[0].id, "k")
  assert_eq(posts[0].title, "Apples & pears")
  assert_eq(posts[0].link, Some("https://garden.example/posts/1"))
  assert_eq(posts[0].author, Some("Cam"))
  assert_eq(posts[0].summary, Some("Summary"))
  assert_eq(posts[0].published_at, Some("2025-06-06T23:00:00Z"))
  assert_eq(posts[2].published_at, None)
  assert_true(posts[1].id != posts[2].id)
  let standalone = @feed.parse_string(
    "<rss version='0.91'><channel><item><title>No ID</title></item></channel></rss>",
  )
  assert_eq(standalone[0].id, posts[1].id)
}

///|
test "RDF items can precede their channel and use Dublin Core aliases" {
  let input =
    #|<r:RDF xmlns:r="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/" xmlns:x="http://purl.org/dc/elements/1.1/">
    #| <item r:about="urn:3"><x:date>2025-06-02T03:04:05.67+01:00</x:date><title>Blue</title><x:creator>Jo</x:creator></item>
    #| <channel><title>Journal</title></channel>
    #|</r:RDF>
  let post = @feed.parse_string(input)[0]
  assert_eq(post.id, "urn:3")
  assert_eq(post.author, Some("Jo"))
  assert_eq(post.published_at, Some("2025-06-02T02:04:05.67Z"))
}

///|
test "Atom respects alternate links, updated fallback, author inheritance and base URL" {
  let input =
    #|<a:feed xmlns:a="http://www.w3.org/2005/Atom" xml:base="/articles/"><a:author><a:name>River</a:name></a:author>
    #| <a:entry><a:id>urn:post</a:id><a:link rel="self" href="metadata"/><a:link href="full"/>
    #| <a:title>Read on</a:title><a:summary>Something new</a:summary><a:updated>2025-06-01T22:00:00-03:00</a:updated></a:entry>
    #|</a:feed>
  let post = @feed.parse_string(
      input,
      source_url="https://example.org/activity",
    )[0]
  assert_eq(post.link, Some("https://example.org/articles/full"))
  assert_eq(post.published_at, Some("2025-06-02T01:00:00Z"))
  assert_eq(post.author, Some("River"))
  assert_eq(post.summary, Some("Something new"))
}

///|
test "JSON Feed body, published precedence, and external link" {
  let input =
    #|{"version":"https://jsonfeed.org/version/1.1","title":"Reading","items":[{"id":"7","content_text":"Hello","external_url":"https://library.example/","date_published":"2023-08-03T22:00:00Z","date_modified":"2024-08-03T22:00:00Z"}]}
  let post = @feed.parse_string(input)[0]
  assert_eq(post.id, "7")
  assert_eq(post.link, Some("https://library.example/"))
  assert_eq(post.published_at, Some("2023-08-03T22:00:00Z"))
  assert_eq(post.summary, Some("Hello"))
}

///|
test "reject unrelated or truncated documents but allow an empty channel" {
  for
    input in [
      "", "{}", "<html></html>", "<rss/>", "<rss><channel><item>", "<rss><channel/></rss>garbage",
    ] {
    let parsed = Some(@feed.parse_string(input)) catch { _ => None }
    assert_eq(parsed, None)
  }
  assert_eq(@feed.parse(b"<rss><channel/></rss>"), [])
}

///|
test "BOMs and supplementary characters survive native XML and JSON decoding" {
  let document = "<rss version='0.9'><channel><item><title>潮汐 𠮷</title></item></channel></rss>"
  for encoding in [@utf16.Big, @utf16.Little] {
    let bytes = @utf16.encode(document, bom=true, endianness=encoding)
    assert_eq(@feed.parse(bytes)[0].title, "潮汐 𠮷")
  }
  let feed =
    #|{"version":"https://jsonfeed.org/version/1","title":"自选","items":[{"id":"7","content_text":"时刻"}]}
  assert_eq(@feed.parse_string("\u{FEFF}" + feed)[0].summary, Some("时刻"))
  let invalid = Some(@feed.parse(b"\xff\xfe\x00")) catch { _ => None }
  assert_eq(invalid, None)
}

///|
test "only default or true web permalink IDs become RSS article links" {
  let document =
    #|<rss version="2.0"><channel>
    #| <item><guid>https://daily.example/first</guid></item>
    #| <item><guid isPermaLink="false">https://daily.example/second</guid></item>
    #| <item><guid>https://daily.example/id</guid><link>https://daily.example/third</link></item>
    #|</channel></rss>
  assert_eq(@feed.parse_string(document).map(p => p.link), [
    Some("https://daily.example/first"),
    None,
    Some("https://daily.example/third"),
  ])
}
