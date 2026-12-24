#!/usr/bin/env node
// Builds Terminal Deck.app on this Mac and opens it.
import { spawnSync } from "node:child_process";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const args = process.argv.slice(2);
if (args.includes("--help") || args.includes("-h")) {
  console.log(`terminal-deck: all your macOS terminals as live thumbnails on the edge of the screen.

  npx @glassboxlab/terminal-deck            build the app into ~/Applications and open it
  npx @glassboxlab/terminal-deck --no-open  build it only

To remove it, quit the app and delete "~/Applications/Terminal Deck.app".`);
  process.exit(0);
}
const stop = msg => { console.error(msg); process.exit(1); };
if (process.platform !== "darwin") stop("Terminal Deck needs macOS.");
if (spawnSync("xcode-select", ["-p"]).status !== 0) stop("Terminal Deck needs Apple's command line tools. Run: xcode-select --install");
spawnSync("osascript", ["-e", 'if application id "com.glassboxlab.terminal-deck" is running then tell application id "com.glassboxlab.terminal-deck" to quit'], { stdio: "ignore" });
console.log("Building Terminal Deck.app, this takes a few seconds...");
if (spawnSync("sh", [join(root, "app", "build.sh")], { stdio: "inherit" }).status !== 0) stop("The build failed.");
if (!args.includes("--no-open")) spawnSync("open", [join(homedir(), "Applications", "Terminal Deck.app")]);
console.log("Look for the small tab on the left edge of the screen. macOS asks once whether it may control Terminal: choose Allow.");
