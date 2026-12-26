// 工作区移植自 bobbymannino/gpui-rss 400cd7ba。并发请求和解析结果按原订阅地址及刷新批次匹配。

///|
pub let background : @scene.Rgba = @scene.rgb(0xFFFFFFU)

///|
#derive(Eq)
priv enum Page {
  Feeds
  Sources
  NewSource
}

///|
priv struct Reader {
  library : Library
  mut page : Page
  mut rows : Array[Row]
  list : @ui.ListState
  sources_scroll : @ui.ScrollHandle
  form_scroll : @ui.ScrollHandle
  errors_scroll : @ui.ScrollHandle
  name : @ui.Entity[@ui.TextInput]
  url : @ui.Entity[@ui.TextInput]
  mut form_error : String?
  mut action_error : String?
  mut generation : Int32
  mut worker : @process.Child?
  failures : Map[String, String]
}

///|
fn Reader::new(library : Library, cx : @ui.Context[Reader]) -> Reader {
  let rows = library.rows()
  {
    library,
    page: Feeds,
    rows,
    list: @ui.ListState::new(rows.length()),
    sources_scroll: @ui.ScrollHandle::new(),
    form_scroll: @ui.ScrollHandle::new(),
    errors_scroll: @ui.ScrollHandle::new(),
    name: cx.new_entity(c => {
      @ui.TextInput::new(
        c,
        placeholder="My favourite blog",
        style=@kit.input_style(),
      )
    }),
    url: cx.new_entity(c => {
      @ui.TextInput::new(
        c,
        placeholder="https://example.com/feed.xml",
        style=@kit.input_style(),
        keyboard_type=Url,
      )
    }),
    form_error: None,
    action_error: None,
    generation: 0,
    worker: None,
    failures: Map([]),
  }
}

///|
let submit_source : @ui.Action = @ui.action("rss::Submit")

///|
let refresh_feeds : @ui.Action = @ui.action("rss::Refresh")

///|
fn install(
  window : @ui.Window,
  app : @ui.App,
  library : Library,
) -> @ui.Entity[Reader] {
  let view = app.new_entity(cx => Reader::new(library, cx))
  window.set_root(app.new_entity(_ => @kit.Root::from_view(view)))
  window.on_closed(() => {
    if view.read(app).worker is Some(worker) {
      worker.kill()
    }
    app.release(view)
  })
  view
}

///|
fn configure(app : @ui.App) -> Unit {
  @kit.setup(app)
  app.bind_keys([
    @ui.KeyBinding::new("enter", submit_source, context="Subscription"),
    @ui.KeyBinding::new("cmd-r", refresh_feeds),
    @ui.KeyBinding::new("ctrl-r", refresh_feeds),
    @ui.KeyBinding::new("f5", refresh_feeds),
  ])
}

///|
pub fn mount(window : @ui.Window, app : @ui.App) -> Unit {
  configure(app)
  load_library(window, app)
}

///|
fn load_library(window : @ui.Window, app : @ui.App) -> Unit {
  let library = Library::open(database_path()) catch {
    error => {
      let message = error.to_string()
      window.set_root(
        app.new_entity(_ => {
          @kit.Root::new(() => {
            @ui.div()
            .size_full()
            .flex_col()
            .p(24.0)
            .gap(16.0)
            .bg(background)
            .child(
              @ui.div()
              .font_weight(600)
              .text_size(20.0)
              .child("Could not load subscriptions"),
            )
            .child(
              "Your saved data was left untouched. Check the file and try again.",
            )
            .child(
              @ui.div()
              .text_size(13.0)
              .text_color(@kit.Theme::global().colors.danger)
              .child(message),
            )
            .child(
              @kit.Button::new("retry-load")
              .label("Try again")
              .on_click(load_library),
            )
            .into_any()
          })
        }),
      )
      return
    }
  }
  let reader = install(window, app, library)
  reader.update(app, (this, cx) => this.reload(cx))
}

///|
fn Reader::reindex(self : Reader) -> Unit {
  self.rows = self.library.rows()
  self.list.reset(self.rows.length())
}

///|
/// 抓取用的 `moonbitlang/core/async` 有自己的事件循环，不能放进 `@worker` 的处理函数，
/// 所以用同一个可执行文件另起进程。
fn spawn_fetcher(
  urls : Array[String],
) -> @process.Child raise @process.ProcessError {
  let child = @process.spawn(@env.args()[0], ["--fetch-feeds"])
  errdefer child.kill()
  child.write_line(Json(urls).stringify())
  child.close_stdin()
  child
}

///|
fn Reader::reload(self : Reader, cx : @ui.Context[Reader]) -> Unit {
  self.generation += 1
  let generation = self.generation
  if self.worker is Some(old) {
    old.kill()
  }
  self.worker = None
  self.failures.clear()
  self.errors_scroll.scroll_to(0.0)
  cx.notify()
  guard !self.library.sources.is_empty() else { return }
  let urls = self.library.sources.map(s => s.url)
  let replies : Map[String, @transport.Reply] = Map([])
  let child = spawn_fetcher(urls) catch {
    @process.ProcessError(message) => {
      self.action_error = Some("Could not start refresh. \{message}")
      return
    }
  }
  cx.listen(child.stderr(), (_, line, _) => eprintln(@utf8.decode_lossy(line)))
  cx.listen(
    child.stdout(),
    (_, bytes, _) => {
      let reply : @transport.Reply = @json.from_json(
        @json.parse(@utf8.decode(bytes)),
      ) catch {
        _ => return // 下方按订阅地址报告缺失的响应。
      }
      match reply {
        Fetched(url, _) | Failed(url, _) => replies[url] = reply
      }
    },
    on_finished=(this, code, cx) => {
      this.finish_refresh(generation, replies, code)
      cx.notify()
    },
  )
  self.worker = Some(child)
}

///|
fn Reader::finish_refresh(
  self : Reader,
  generation : Int32,
  replies : Map[String, @transport.Reply],
  code : Int32,
) -> Unit {
  guard generation == self.generation else { return }
  self.worker = None
  let mut changed = false
  for source in self.library.sources {
    match replies.get(source.url) {
      Some(Fetched(_, posts)) => {
        source.replace_posts(posts)
        changed = true
      }
      Some(Failed(_, message)) => self.failures[source.url] = message
      None =>
        self.failures[source.url] = "No response from the feed worker (exit \{code})."
    }
  }
  if changed {
    self.reindex()
    self.library.save() catch {
      e => self.action_error = Some("Could not save posts. \{e}")
    }
  }
}

///|
fn Reader::select(
  self : Reader,
  page : Page,
  window : @ui.Window,
  cx : @ui.Context[Reader],
) -> Unit {
  self.page = page
  if page is NewSource {
    self.name.read(cx.app()).focus_handle().focus(window)
  } else {
    window.blur()
  }
  cx.notify()
}

///|
fn Reader::submit(
  self : Reader,
  window : @ui.Window,
  cx : @ui.Context[Reader],
) -> Unit {
  let app = cx.app()
  let name = self.name.read(app).text()
  let url = self.url.read(app).text()
  self.library.add(name, url) catch {
    CannotSave(message) => {
      self.form_error = Some(message)
      cx.notify()
      return
    }
    e => {
      self.form_error = Some("Could not save the source. \{e}")
      cx.notify()
      return
    }
  }
  self.form_error = None
  self.name.update(app, (field, cx) => field.set_text("", cx))
  self.url.update(app, (field, cx) => field.set_text("", cx))
  self.name.read(app).focus_handle().focus(window)
  self.reload(cx)
}

///|
fn Reader::delete(
  self : Reader,
  url : String,
  cx : @ui.Context[Reader],
) -> Unit {
  self.library.delete(url) catch {
    e => {
      self.action_error = Some("Could not delete the source. \{e}")
      cx.notify()
      return
    }
  }
  self.reindex()
  self.reload(cx)
}

///|
fn Reader::open_post(
  self : Reader,
  article : Article,
  cx : @ui.Context[Reader],
) -> Unit {
  self.action_error = None
  self.library.mark_read(article) catch {
    e => self.action_error = Some("Could not mark the post as read. \{e}")
  }
  cx.notify()
  guard article.post.link is Some(raw) else { return }
  guard @transport.article_url(raw) is Some(url) else {
    self.action_error = Some("This post has no valid web address.")
    return
  }
  let (program, args) = match @async.platform {
    MacOS => ("/usr/bin/open", [url])
    Windows => ("rundll32.exe", ["url.dll,FileProtocolHandler", url])
    _ => ("xdg-open", [url])
  }
  let child = @process.spawn(program, args) catch {
    @process.ProcessError(message) => {
      self.action_error = Some("Could not open the browser. \{message}")
      return
    }
  }
  child.close_stdin()
  cx.listen(child.stdout(), (_, _, _) => (), on_finished=(this, status, cx) => {
    if status != 0 {
      this.action_error = Some("Could not open the browser (exit \{status}).")
      cx.notify()
    }
  })
}
