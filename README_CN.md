# Terminal Deck

**把 Mac 上所有终端变成屏幕边上的实时缩略图。** 鼠标碰一下小标签，看看每个终端在做什么，点一个，真正的窗口就到眼前。

[English](README.md) | 中文

![Terminal Deck 演示](assets/demo.gif)

<sub>演示用的是虚构项目，里面的侧栏就是 app 自己的页面。</sub>

我经常开着 20 多个终端，大多在跑 AI 编程助手，总是互相盖住找不到。Terminal Deck 不替换你的终端，只整理你已经打开的窗口，什么都不用重启。

## 安装

```bash
npx @glassboxlab/terminal-deck
```

或者从源码安装：

```bash
git clone https://github.com/glassboxlab/terminal-deck && cd terminal-deck
sh app/build.sh && open ~/Applications/"Terminal Deck.app"
```

app 在你的 Mac 上现场构建，只要几秒。需要 macOS 12 以上和苹果命令行工具（`xcode-select --install`）。macOS 会问一次是否允许控制 Terminal，请选**允许**。

## 功能

- **平时藏起来**：小标签标出位置，碰一下滑出来，移开就收回去。
- **四边都能吸附**：拖到屏幕左、右、上、下，自动吸住并记住。
- **一眼看清状态**：实时文字、文件夹名；Claude Code 会话还显示标题和状态：绿点是在跑，*needs you* 是等你批准，或者显示已经等了你多久。
- **窗口大小随意**：调整一个终端的大小或位置，其他的会跟着排到它后面，切换时不会乱。
- **也可以各有各的大小**：按 `⌘E`，每个终端保留自己的大小和位置；分屏时临时借用，退出后恢复原样。
- **同时看多个**：两个并排、一大三小、四宫格或全部铺开；按住 ⌘ 点卡片可以自己挑。
- **新开终端**：在主目录，或在选中终端的同一个文件夹。

| 快捷键（先点一下侧栏） | |
|---|---|
| `↑` `↓` / `Enter` | 逐个翻看 / 进入窗口打字 |
| `⌘N` / `⇧⌘N` | 新终端 / 同一文件夹 |
| `⌘+` / `⌘−` / `⌘0` | 终端变大 / 变小 / 铺满屏幕 |
| `⌘E` | 统一大小 / 各自大小 |
| `⌘T` | 侧栏一直显示 |

## 限制

- 为系统自带的 **Terminal.app** 而做。Cursor、VS Code、iTerm2 等应用里的终端会列出来，但点击只能切到那个应用。
- 缩略图只有文字，没有颜色。
- 只有 Claude Code 能显示状态，其他只显示正在运行的程序名。
- 还没测过多显示器和 Terminal 全屏模式，欢迎反馈。

## 隐私

数据不离开你的 Mac。app 会在 `127.0.0.1` 的随机端口上启动一个小服务，只回应带有本次启动密钥的请求，因为页面会显示终端里的内容。它只读程序名，不读参数。没有依赖，也没有统计。

MIT 许可，[GlassBox Lab](https://github.com/glassboxlab) 出品。与 Apple、Anthropic 无关。
