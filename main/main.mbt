///|
async fn main {
  if @env.args() is [_, "--fetch-feeds"] {
    @transport.fetch_feeds()
    return
  }
  let app = @ui.App::new()
  if app.text_system().load_system_fonts() == 0 {
    println("Moonbow: 没有找到系统字体，文字不会显示")
  }
  let options = @host.WindowOptions::new(
    title="GPUI RSS",
    width=1024.0,
    height=732.0,
    background=@app.background,
  )
  @host.run(app, options, @app.mount)
}
