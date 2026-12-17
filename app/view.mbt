// 布局及交互改编自 Bobby Mannino 的 GPUI RSS 400cd7ba。控件、配色和焦点管理使用 Moonbow Kit。

///|
fn Reader::nav_item(
  self : Reader,
  page : Page,
  compact : Bool,
  cx : @ui.Context[Reader],
) -> @ui.Div {
  let (id, label) = match page {
    Feeds => ("nav-feeds", if compact { "Feeds" } else { "All" })
    Sources => ("nav-sources", if compact { "Sources" } else { "All" })
    NewSource => ("nav-new", "New")
  }
  let colors = @kit.Theme::global().colors
  let select = cx.handler((this, window, cx) => this.select(page, window, cx))
  let item = @ui.div()
    .id(id)
    .tab_index(0)
    .cursor_pointer()
    .flex_row()
    .items_center()
    .h(if compact { 36.0 } else { 28.0 })
    .rounded(6.0)
    .px(8.0)
    .text_size(14.0)
    .font_weight(500)
    .text_color(colors.sidebar_foreground)
    .on_click((_, window, app) => select(window, app))
    .on_key_down((event, window, app) => {
      if event.keystroke.key is ("enter" | "space") && !event.is_held {
        window.stop_propagation()
        select(window, app)
      }
    })
    .child(label)
  if compact {
    item.flex_1().justify_center() |> ignore
  }
  if self.page == page {
    item.bg(colors.sidebar_accent).text_color(colors.sidebar_accent_foreground)
  } else {
    item.hover(s => s.bg(colors.accent)).focus(s => s.bg(colors.accent))
  }
}

///|
fn Reader::navigation(
  self : Reader,
  width : Float,
  compact : Bool,
  cx : @ui.Context[Reader],
) -> @ui.Div {
  let colors = @kit.Theme::global().colors
  let bar = @ui.div()
    .bg(colors.sidebar)
    .flex_none()
    .border_color(colors.sidebar_border)
  if compact {
    bar
    .flex_row()
    .p(8.0)
    .gap(4.0)
    .border_b(1.0)
    .child(self.nav_item(Feeds, true, cx))
    .child(self.nav_item(Sources, true, cx))
    .child(self.nav_item(NewSource, true, cx))
  } else {
    let label = (name : String) => {
      @ui.div()
      .h(32.0)
      .flex_row()
      .items_center()
      .px(8.0)
      .text_size(12.0)
      .font_weight(500)
      .text_color(colors.muted_foreground)
      .child(name)
    }
    bar
    .flex_col()
    .p(12.0)
    .w((width / 4.0).clamp(min=164.0, max=256.0))
    .border_r(1.0)
    .child(label("Feeds"))
    .child(self.nav_item(Feeds, false, cx))
    .child(label("Sources"))
    .child(self.nav_item(Sources, false, cx))
    .child(@ui.div().h(8.0))
    .child(self.nav_item(NewSource, false, cx))
  }
}

///|
fn post_row(row : Row, index : Int32, cx : @ui.Context[Reader]) -> @ui.Div {
  let colors = @kit.Theme::global().colors
  let article = row.article
  let title = if article.post.title.is_blank() {
    "Untitled"
  } else {
    article.post.title
  }
  let open = cx.handler((this, _, cx) => this.open_post(article, cx))
  let element = @ui.div()
    .id("post-\{index}")
    .tab_index(0)
    .w_full()
    .flex_row()
    .items_center()
    .py(12.0)
    .pr(14.0)
    .gap(4.0)
    .border_b(1.0)
    .border_color(colors.border)
    .cursor_pointer()
    .hover(style => style.bg(colors.accent))
    .focus(style => style.bg(colors.accent))
    .on_click((_, window, app) => open(window, app))
    .on_key_down((event, window, app) => {
      if event.keystroke.key == "enter" && !event.is_held {
        window.stop_propagation()
        open(window, app)
      }
    })
    .child(
      @ui.div()
      .min_w(0.0)
      .flex_1()
      .flex_col()
      .child(
        @ui.div()
        .text_size(16.0)
        .font_weight(500)
        .line_height(24.0)
        .whitespace_normal()
        .child(title),
      )
      .child(
        @ui.div()
        .text_size(14.0)
        .line_height(24.0)
        .text_color(colors.muted_foreground)
        .whitespace_normal()
        .child(row.meta),
      ),
    )
  if article.read_at is Some(_) {
    element.child(@icons.icon(Eye).size(16.0).flex_none()) |> ignore
  }
  element
}

///|
fn prompt_delete(
  name : String,
  remove : (@ui.Window, @ui.App) -> Unit,
  window : @ui.Window,
) -> Unit {
  let (width, _) = window.viewport_size()
  @kit.open_alert_dialog(window, (alert, _, _) => {
    alert
    .confirm()
    .centered()
    .width((width - 32.0).min(420.0))
    .title("Delete “\{name}”?")
    .description("This source will be removed. You can add it again later.")
    .ok_text("Delete")
    .ok_variant(Danger)
    .cancel_text("Cancel")
    .on_ok((_, window, app) => {
      remove(window, app)
      true
    })
  })
  |> ignore
}

///|
fn source_row(
  source : Source,
  i : Int32,
  cx : @ui.Context[Reader],
) -> @kit.ContextMenu {
  let colors = @kit.Theme::global().colors
  let url = source.url
  let name = source.name
  let remove = cx.handler((this, _, cx) => this.delete(url, cx))
  let row = @ui.div()
    .id("source-\{i}")
    .flex_none()
    .flex_row()
    .w_full()
    .items_center()
    .py(12.0)
    .pr(12.0)
    .gap(12.0)
    .border_b(1.0)
    .border_color(colors.border)
    .child(
      @ui.div()
      .min_w(0.0)
      .flex_1()
      .flex_col()
      .gap(4.0)
      .child(@ui.div().font_weight(500).whitespace_normal().child(name))
      .child(
        @ui.div()
        .text_size(14.0)
        .text_color(colors.muted_foreground)
        .whitespace_normal()
        .child(url),
      ),
    )
    .child(
      @kit.Button::new("delete-\{i}")
      .danger()
      .icon(Trash)
      .tooltip("Delete source")
      .on_click((window, _) => prompt_delete(name, remove, window)),
    )
  @kit.context_menu(row, "source-menu-\{i}", (menu, _, _) => {
    menu
    .item(
      @kit.PopupMenuItem::new("Copy Title").on_click((_, _, app) => {
        app.write_clipboard(name)
      }),
    )
    .item(
      @kit.PopupMenuItem::new("Copy URL").on_click((_, _, app) => {
        app.write_clipboard(url)
      }),
    )
    .separator()
    .item(
      @kit.PopupMenuItem::new("Delete Source").on_click((_, window, _) => {
        prompt_delete(name, remove, window)
      }),
    )
  })
}

///|
fn Reader::form(self : Reader, cx : @ui.Context[Reader]) -> @ui.Div {
  let submit = cx.handler((this, window, cx) => this.submit(window, cx))
  let field = (label : String, input : @ui.Entity[@ui.TextInput]) => {
    @ui.div()
    .flex_col()
    .gap(6.0)
    .flex_none()
    .text_size(14.0)
    .child(@ui.div().font_weight(500).child(label))
    .child(input)
  }
  let column = @ui.div()
    .flex_col()
    .gap(16.0)
    .w_full()
    .max_w(480.0)
    .flex_none()
    .child(field("Name", self.name))
    .child(field("Feed URL", self.url))
  if self.form_error is Some(message) {
    column.child(
      @ui.div()
      .whitespace_normal()
      .text_size(14.0)
      .text_color(@kit.Theme::global().colors.danger)
      .child(message),
    )
    |> ignore
  }
  column.child(
    @ui.div()
    .flex_row()
    .justify_end()
    .child(
      @kit.Button::new("add-source")
      .label("Add source")
      .primary()
      .on_click(submit),
    ),
  )
  |> ignore
  @ui.div()
  .flex_col()
  .flex_1()
  .min_h(0.0)
  .overflow_y_scroll(self.form_scroll)
  .key_context("Subscription")
  .on_action(submit_source, submit)
  .child(column)
}

///|
fn Reader::heading(self : Reader, cx : @ui.Context[Reader]) -> @ui.Div {
  let text = match self.page {
    Feeds => "Feeds"
    Sources => "Sources"
    NewSource => "New source"
  }
  let bar = @ui.div()
    .flex_none()
    .flex_row()
    .items_center()
    .justify_between()
    .h(32.0)
    .child(@ui.div().font_weight(600).text_size(20.0).child(text))
  if self.page is Feeds && !self.library.sources.is_empty() {
    bar.child(
      @kit.Button::new("refresh")
      .ghost()
      .icon(RefreshCw)
      .tooltip("Refresh feeds")
      .disabled(self.worker is Some(_))
      .on_click(cx.handler((this, _, cx) => this.reload(cx))),
    )
    |> ignore
  }
  bar
}

///|
fn Reader::add_status(
  self : Reader,
  content : @ui.Div,
  height : Float,
  cx : @ui.Context[Reader],
) -> Unit {
  let colors = @kit.Theme::global().colors
  if self.action_error is Some(message) {
    content.child(
      @ui.div()
      .flex_none()
      .flex_row()
      .gap(6.0)
      .items_center()
      .child(
        @ui.div()
        .min_w(0.0)
        .flex_1()
        .whitespace_normal()
        .text_size(14.0)
        .text_color(colors.danger)
        .child(message),
      )
      .child(
        @kit.Button::new("dismiss-error")
        .xsmall()
        .ghost()
        .icon(X)
        .tooltip("Dismiss")
        .on_click(
          cx.handler((this, _, cx) => {
            this.action_error = None
            cx.notify()
          }),
        ),
      ),
    )
    |> ignore
  }
  if self.page is NewSource {
    return
  }
  if self.worker is Some(_) {
    content.child(
      @ui.div()
      .flex_row()
      .items_center()
      .gap(8.0)
      .text_color(colors.muted_foreground)
      .child(@kit.Spinner::new().small())
      .child("Loading posts…"),
    )
    |> ignore
  }
  if !self.failures.is_empty() {
    let errors = @ui.div()
      .flex_col()
      .max_h(height * 0.25)
      .min_h(0.0)
      .overflow_y_scroll(self.errors_scroll)
      .text_size(14.0)
      .text_color(colors.danger)
    for source in self.library.sources {
      if self.failures.get(source.url) is Some(reason) {
        errors.child(
          @ui.div()
          .flex_none()
          .whitespace_normal()
          .child("\{source.name}: \{reason}"),
        )
        |> ignore
      }
    }
    content.child(errors) |> ignore
  }
}

///|
impl @ui.Render for Reader with fn render(self, window, cx) {
  let (width, height) = window.viewport_size()
  let compact = width < 640.0
  let colors = @kit.Theme::global().colors
  let root = @ui.div()
    .size_full()
    .bg(colors.background)
    .text_color(colors.foreground)
    .text_size(16.0)
    .on_action(refresh_feeds, cx.handler((this, _, cx) => this.reload(cx)))
  if compact {
    root.flex_col() |> ignore
  } else {
    root.flex_row() |> ignore
  }
  let pad : Float = if height < 400.0 {
    12.0
  } else if compact {
    16.0
  } else {
    24.0
  }
  let body = @ui.div()
    .flex_1()
    .min_w(0.0)
    .min_h(0.0)
    .flex_col()
    .p(pad)
    .gap(if height < 400.0 { 8.0 } else { 16.0 })
    .child(self.heading(cx))
  self.add_status(body, height, cx)
  match self.page {
    NewSource => body.child(self.form(cx)) |> ignore
    _ if self.library.sources.is_empty() =>
      body.child(
        @ui.div()
        .id("empty-add")
        .cursor_pointer()
        .text_color(colors.muted_foreground)
        .whitespace_normal()
        .child("No sources yet. Add one from Sources → New.")
        .on_click(
          cx.listener((this, _, window, cx) => {
            this.select(NewSource, window, cx)
          }),
        ),
      )
      |> ignore
    Sources => {
      let sources = @ui.div()
        .flex_col()
        .flex_1()
        .min_h(0.0)
        .overflow_y_scroll(self.sources_scroll)
      for i, source in self.library.sources {
        sources.child(source_row(source, i, cx)) |> ignore
      }
      body.child(sources) |> ignore
    }
    Feeds if self.rows.is_empty() =>
      if self.worker is None {
        body.child(
          @ui.div().text_color(colors.muted_foreground).child("No posts yet."),
        )
        |> ignore
      }
    Feeds => {
      let rows = self.rows
      body.child(
        @ui.list(self.list, @ui.div().w_full().flex_1().min_h(0.0).style(), i => {
          post_row(rows[i], i, cx)
        }),
      )
      |> ignore
    }
  }
  root.child(self.navigation(width, compact, cx)).child(body).into_any()
}
