///|
fn screenshot(
  window : @ui.Window,
  name : String,
  w : Int32,
  h : Int32,
) -> Unit raise {
  guard @env.get_env_var("GPUI_RSS_SCREENSHOTS") is Some(dir) else { return }
  let rgba = @gpu.render_offscreen(
    window.scene(),
    window.atlas(),
    background,
    w.reinterpret_as_uint(),
    h.reinterpret_as_uint(),
  )
  let image = @raster.Image::of(w, h, Rgba8, rgba)
  @fs.write_file(dir + "/" + name + ".png", @png.encode(image))
}

///|
fn click(
  window : @ui.Window,
  x : Float,
  y : Float,
  button~ : @ui.MouseButton = Left,
) -> Unit {
  let position : @ui.Point = { x, y, }
  let modifiers = @ui.Modifiers::none()
  window.dispatch_mouse_event(Move({ position, modifiers, }))
  window.dispatch_mouse_event(Down({ button, position, modifiers, }))
  window.dispatch_mouse_event(Up({ button, position, modifiers, }))
}

///|
fn sample_library(path : String) -> Library raise {
  let db = Library::open(path)
  db.add("Field notes", "https://notes.example.org/feed.xml")
  db.add("Observatory Journal", "https://observatory.example.org/atom")
  let titles = [
    "Following the tide lines", "A new map of the winter sky", "Photographing the shoreline at low tide",
    "Three evenings under the Perseids", "On the migration of arctic terns", "First light for the wide-field camera",
    "A field guide to the northern coast", "A closer look at Saturn’s rings", "Recording the sounds of a salt marsh",
    "The waning crescent at dawn", "Inside the coastal archive",
  ]
  let items = [StringBuilder(), StringBuilder()]
  for i, title in titles {
    items[i % 2].write_string(
      "<item><title>\{title}</title><guid>article-\{i}</guid><pubDate>\{27-i} Sep 2026 10:30:00 GMT</pubDate></item>",
    )
  }
  for i, source in db.sources {
    source.replace_posts(articles(items[i].to_string()))
  }
  db.mark_read(db.sources[1].posts[1])
  db
}

///|
async test "mouse navigation, read state, IME subscription validation, compact layout and delete cancellation" {
  let dir = @async_fs.tmpdir(prefix="rss-window")
  defer @async_fs.remove(dir, recursive=true)
  let db = sample_library(dir + "/db.json")
  let app = @ui.App::new()
  app.text_system().load_system_fonts() |> ignore
  let mut now = 0.0
  app.set_clock(() => now)
  let window = @ui.Window::new(app)
  configure(app)
  let reader = install(window, app, db)
  let desktop = () => window.render_root(1024.0, 732.0, 1.0) |> ignore
  let phone = () => window.render_root(360.0, 600.0, 1.0) |> ignore
  desktop()
  click(window, 325.0, 105.0)
  desktop()
  screenshot(window, "feeds", 1024, 732)
  assert_true(Library::open(db.path).sources[0].posts[0].read_at is Some(_))
  assert_eq(db.sources[1].posts[0].read_at, None)
  click(window, 40.0, 118.0)
  desktop()
  screenshot(window, "sources", 1024, 732)
  assert_true(reader.read(app).page is Sources)
  click(window, 971.0, 110.0)
  desktop()
  now += 500.0
  app.poll_background() |> ignore
  desktop()
  screenshot(window, "delete", 1024, 732)
  assert_true(@kit.has_active_dialog(window))
  window.dispatch_key_down({
    keystroke: @ui.Keystroke::parse("escape"),
    is_held: false,
  })
  |> ignore
  desktop()
  now += 500.0
  app.poll_background() |> ignore
  desktop()
  assert_false(@kit.has_active_dialog(window))
  assert_eq(db.sources.map(s => s.name), ["Field notes", "Observatory Journal"])
  click(window, 40.0, 153.0)
  desktop()
  assert_true(reader.read(app).page is NewSource)
  window.dispatch_ime_commit("北岸日记")
  desktop()
  assert_eq(reader.read(app).name.read(app).text(), "北岸日记")
  window.focus_next()
  desktop()
  window.dispatch_ime_commit("https://notes.example.org/feed.xml/")
  desktop()
  screenshot(window, "new-source", 1024, 732)
  window.dispatch_key_down({
    keystroke: @ui.Keystroke::parse("enter"),
    is_held: false,
  })
  |> ignore
  desktop()
  assert_true(
    reader.read(app).form_error is Some(message) &&
    message.contains("Field notes"),
  )
  phone()
  screenshot(window, "compact-form", 360, 600)
  click(window, 45.0, 24.0)
  phone()
  assert_true(reader.read(app).page is Feeds)
  screenshot(window, "compact-feeds", 360, 600)
  click(window, 175.0, 26.0)
  phone()
  assert_true(reader.read(app).page is Sources)
  screenshot(window, "compact-sources", 360, 600)
}

///|
async test "source menu copies the selected URL and deleting the last source persists" {
  let dir = @async_fs.tmpdir(prefix="rss-menu")
  defer @async_fs.remove(dir, recursive=true)
  let db = Library::open(dir + "/db.json")
  db.add("Morning news", "https://daily.example/news.xml")
  let app = @ui.App::new()
  app.text_system().load_system_fonts() |> ignore
  app.set_reduce_motion(true)
  configure(app)
  let window = @ui.Window::new(app)
  let reader = install(window, app, db)
  let render = () => window.render_root(1024.0, 732.0, 1.0) |> ignore
  render()
  click(window, 40.0, 118.0)
  render()
  click(window, 300.0, 100.0, button=Right)
  render()
  screenshot(window, "context-menu", 1024, 732)
  click(window, 346.0, 145.0)
  render()
  assert_eq(app.read_clipboard(), Some("https://daily.example/news.xml"))
  click(window, 971.0, 110.0)
  render()
  click(window, 675.0, 395.0)
  render()
  assert_true(reader.read(app).library.sources.is_empty())
  assert_true(Library::open(db.path).sources.is_empty())
  assert_true(reader.read(app).worker is None)
  click(window, 310.0, 80.0)
  render()
  assert_true(reader.read(app).page is NewSource)
}

///|
async test "a stale refresh cannot replace newer posts and failed sources retain cached data" {
  let dir = @async_fs.tmpdir(prefix="rss-cache")
  defer @async_fs.remove(dir, recursive=true)
  let db = sample_library(dir + "/db.json")
  let app = @ui.App::new()
  let reader = app.new_entity(cx => Reader::new(db, cx))
  let first = db.sources[0].url
  let second = db.sources[1].url
  let updated = articles(
    "<item><guid>article-0</guid><title>New headline</title></item>",
  )
  let responses : Map[String, @transport.Reply] = Map([])
  responses[first] = Fetched(first, updated)
  responses[second] = Failed(second, "HTTP 503")
  db.mark_read(db.sources[0].posts[0])
  reader.update(app, (this, _) => this.finish_refresh(0, responses, 0))
  reader.update(app, (this, _) => this.finish_refresh(-1, Map([]), 1))
  let cached = Library::open(db.path)
  assert_eq(cached.sources[0].posts[0].post.title, "New headline")
  assert_true(cached.sources[0].posts[0].read_at is Some(_))
  assert_eq(
    cached.sources[1].posts[0].post.title,
    "A new map of the winter sky",
  )
  assert_eq(reader.read(app).failures.get(first), None)
  assert_eq(reader.read(app).failures.get(second), Some("HTTP 503"))
}
