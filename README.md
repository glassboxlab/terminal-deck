# Terminal Deck

**All your macOS terminals as live thumbnails on the edge of the screen.** Hover over a small tab, see what every terminal is doing, click one, and the real window comes up.

English | [中文](README_CN.md)

![Terminal Deck: the deck slides out, a click brings up a terminal, and a layout shows four at once](assets/demo.gif)

<sub>Recreated with made-up projects. The deck in it is the app's own page.</sub>

I had more than 20 terminals open, most of them running coding agents, and kept losing them under each other. Terminal Deck does not replace your terminal. It arranges the windows you already have, so nothing has to be restarted.

## Install

```bash
npx @glassboxlab/terminal-deck
```

Or from source:

```bash
git clone https://github.com/glassboxlab/terminal-deck && cd terminal-deck
sh app/build.sh && open ~/Applications/"Terminal Deck.app"
```

This builds the app on your Mac in a few seconds. You need macOS 12 or later and Apple's command line tools (`xcode-select --install`). macOS asks once whether Terminal Deck may control Terminal: choose **Allow**.

## What it does

- **Hides until you need it.** A small tab marks where the deck is. Touch it and the deck slides out; move away and it hides again.
- **Sticks to any edge.** Drag it to the left, right, top or bottom of the screen. It snaps there and remembers.
- **Shows what each terminal is doing.** Live text, folder name, and for Claude Code sessions the title and state: a green dot for working, *needs you* for a permission prompt, or how long it has been your turn.
- **Any window size.** Resize or move one terminal and the others take the same place behind it, so switching never leaves a mess.
- **Or a size for each.** Press `⌘E` and every terminal keeps its own size and place. A layout borrows them and puts them back.
- **Several at once.** Two side by side, one big and three small, four in a grid, or all of them. ⌘-click cards to choose which.
- **New terminals** in your home folder, or in the folder of the selected one.

| Keys (click the deck first) | |
|---|---|
| `↑` `↓` / `Enter` | flip through terminals / start typing in one |
| `⌘N` / `⇧⌘N` | new terminal / in the same folder |
| `⌘+` / `⌘−` / `⌘0` | terminals larger / smaller / fill the screen |
| `⌘E` | one size for all / every terminal its own size |
| `⌘T` | always show the deck |

## Limits

- Made for Apple's **Terminal.app**. Terminals inside Cursor, VS Code, iTerm2 and other apps are listed, but a click only brings that app forward: they do not let others read or move their terminals this way.
- Thumbnails are text without colors.
- State is shown for Claude Code only. Everything else shows the name of the running program.
- Not tested yet: several displays, and Terminal in full-screen mode. Reports are welcome.

## Privacy

Nothing leaves your Mac. The app starts a small server on `127.0.0.1`, on a random port, that answers only requests with a key made up at each start, because the page shows what is in your terminals. It reads program names, never their arguments. It has no dependencies, and no analytics.

It reads `ps`, `lsof`, the text Terminal shows (through AppleScript), and the small state files in `~/.claude/sessions`.

## Try the page without the app

```bash
python3 server/server.py --demo
```

## Development

`app/TerminalDeck.swift` is the window, the tab and the placing of terminals. `server/` is the page and what it needs, in plain Python. Run the tests with `npm test`. `SWIFT_FLAGS="-D SELFTEST" sh app/build.sh /tmp/deck` builds a version that walks through every edge by itself and prints where things are; it moves your real Terminal windows.

To remove Terminal Deck, quit it and delete the app.

MIT, by [GlassBox Lab](https://github.com/glassboxlab). Not affiliated with Apple or Anthropic.
