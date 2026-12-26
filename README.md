# GPUI RSS

RSS 阅读器。

> 本项目用 [Moonbow](https://github.com/xlz-star/moonbow)（mb）框架改写自 [bobbymannino/gpui-rss](https://github.com/bobbymannino/gpui-rss)。原版使用 Rust 和 GPUI，这一版使用 MoonBit。

## 功能

- 支持 RSS（含 RDF）、Atom 和 JSON Feed
- 添加和删除订阅源，手动刷新，记录已读状态
- 点击文章后用系统浏览器打开

## 运行

先安装 [MoonBit 工具链](https://www.moonbitlang.com/download/)、Node.js 和系统的 C 编译器，然后在仓库根目录执行：

```sh
moon run main
```

数据存在系统数据目录的 `gpui-rss-moonbit/db.json`，可以用环境变量 `GPUI_RSS_DB` 指定其他位置。

项目使用 Moonbow 0.13。装了它的命令行工具 [mb](https://github.com/xlz-star/moonbow/tree/main/cli)（0.14.0 以上）的话，也可以用：

```sh
mb run     # 运行
mb build   # 打包成桌面应用，macOS 上是 _build/macos/release/ 里的 .app
```

目前只在 macOS 上验证过构建、测试和运行。`cmd/` 下有安卓、iOS、鸿蒙的入口代码，但没有配套的原生工程，还不能直接打包。

## 和原版的关系

基于原版的 [400cd7ba](https://github.com/bobbymannino/gpui-rss/tree/400cd7ba) 版改写。布局、交互和 JSON 存储格式参考原版。这一版重写了订阅解析和网络请求，新增窄窗口导航和手动刷新，数据和原版分开保存。

这是独立维护的改写版，这一版的问题请提到本仓库，不要打扰原作者。

## 许可证

MIT，与原版相同，原作者的版权声明见 [LICENSE](LICENSE)。依赖的许可证见 [NOTICE](NOTICE) 和 [LICENSES/](LICENSES/)。
