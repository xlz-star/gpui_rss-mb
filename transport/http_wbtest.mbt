///|
test "reject unsafe browser and subscription URLs, normalize host and remove fragments" {
  for
    bad in [
      "file:///tmp/x", "javascript:alert(1)", "data:text/html,test", "https://",
      "https://a.example:99999", "https://a.example/\r\nx", "https://user:pass@example.com/",
    ] {
    assert_eq(subscription_url(bad), None)
    assert_eq(article_url(bad), None)
  }
  assert_eq(
    subscription_url("https://EXAMPLE.com:443/a#b"),
    Some("https://example.com/a"),
  )
  assert_eq(
    article_url("https://example.com/a#b"),
    Some("https://example.com/a#b"),
  )
}

///|
test "proxy bypass observes host boundaries and local feeds" {
  let rules = " localhost, .Example.Org, news.test:8080 "
  for
    host in [
      "127.0.0.1", "[::1]", "news.test:8080", "example.org", "news.example.org",
    ] {
    assert_true(bypass_proxy(web_url("http://" + host).unwrap(), rules))
  }
  for
    host in [
      "badexample.org", "news.test:8081", "example.org.test", "127.example.com",
    ] {
    assert_false(bypass_proxy(web_url("https://" + host).unwrap(), rules))
  }
}

///|
async test "HTTP redirects resolve against the final URL and non-success responses are isolated" {
  @async.with_timeout(4000, () => {
    let server = @http.Server(@socket.Addr::parse("127.0.0.1:0"))
    defer server.close()
    let origin = "http://\{server.local_addr()}"
    @async.with_task_group(group => {
      group.spawn_bg(() => {
        for _ in 0..<3 {
          let socket = server.accept()
          defer socket.close()
          let req = socket.read_request()
          match req.path {
            "/feed" =>
              socket.send_response(302, "Found", extra_headers={
                "Location": "content/rss",
              })
            "/content/rss" => {
              socket.send_response(200, "OK", extra_headers={
                "Content-Encoding": "gzip",
              })
              socket.write(
                @gzip.compress(
                  b"<rss><channel><item><link>details</link><title>Received</title></item></channel></rss>",
                ),
              )
            }
            _ => socket.send_response(503, "Unavailable")
          }
          socket.end_response()
        }
      })
      let replies = @async.all([
        () => fetch(origin + "/feed"),
        () => fetch(origin + "/error"),
      ])
      guard replies is [Fetched(url, [item]), Failed(_, error)] else {
        fail(Json(replies).stringify())
      }
      assert_eq(url, origin + "/feed")
      assert_eq(item.title, "Received")
      assert_eq(item.link, Some(origin + "/content/details"))
      assert_true(error.contains("503"))
    })
  })
}
