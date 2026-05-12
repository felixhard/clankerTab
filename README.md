# ClankerTab

ClankerTab is a small macOS menu bar app for keeping Claude and Codex usage limits visible.

It shows a compact menu with separate Claude and Codex tabs:

- 🦾 Claude: 5-hour session usage, weekly usage, and Claude Design usage when Claude exposes it.
- 💡 Codex: 5-hour session usage and weekly usage.

The app is built as a Swift Package and bundles into a lightweight menu bar app with no Dock icon.

## Summary

ClankerTab keeps Claude and Codex usage visible from the macOS menu bar. It prefers live account data when available, falls back to local usage/session files when needed, and provides quick refresh, provider visibility, and launch-at-login settings. The project builds with Swift Package Manager and can be bundled, installed, and launched with the included `Makefile`.

## 📋 Requirements

- 💻 macOS 14 or newer
- 🧰 Swift toolchain / Xcode command line tools
- 🍪 A logged-in Claude account in a supported Chromium browser for live Claude stats
- 🪪 A logged-in Codex CLI for live Codex stats

## 🏗️ Build

```sh
swift build
```

## 🎁 Bundle The App

```sh
make app
```

This creates:

```text
build/ClankerTab.app
```

## ⚡ Install And Run

```sh
make run
```

This installs the app to `~/Applications/ClankerTab.app` and launches it.

To stop the running app:

```sh
make kill
```

## 🧳 Clone And Run On Another Mac

1. Authenticate to GitHub on the new machine (`gh auth login`) or ensure your Git credentials are already set up.
2. Clone the private repo:

```sh
git clone https://github.com/felixhard/clankerTab.git
cd clankerTab
```

3. Build and run:

```sh
swift build
make run
```

Optional app bundle build:

```sh
make app
```

## 📈 How Usage Data Works

### 🦾 Claude

ClankerTab first tries to read Claude usage from Claude's web API using your browser `sessionKey` cookie. Supported Chromium-style browsers are listed in `BrowserCookies.swift`.

If live Claude usage cannot be fetched, the app falls back to scanning local Claude JSONL files in:

```text
~/.claude/projects
```

The local fallback is an estimate based on local prompts and token usage. The live web API is the better source for actual plan-limit percentages and reset times.

### 💡 Codex

ClankerTab first tries to read Codex usage from the same OAuth-backed endpoint used by CodexBar:

```text
https://chatgpt.com/backend-api/wham/usage
```

It uses the local Codex auth file:

```text
~/.codex/auth.json
```

If `CODEX_HOME` is set, ClankerTab uses `$CODEX_HOME/auth.json` and `$CODEX_HOME/sessions` instead.

If the OAuth request fails, the app falls back to the latest local Codex `rate_limits` snapshots in:

```text
~/.codex/sessions
```

If Codex stats are missing or stale, run `codex login` or use Codex once, then refresh ClankerTab.

## 🎛️ Settings

The settings window lets you configure:

- ⏱️ Refresh interval
- 👀 Which providers appear in the menu
- 🚦 Launch at login

Claude and Codex plan labels and usage limits come from their live data when available.

## 🗒️ Notes

The app stores a cached Claude browser session cookie in:

```text
~/Library/Application Support/ClankerTab/session.txt
```

This avoids repeated Keychain prompts. Delete that file if you want ClankerTab to re-read the Claude cookie from your browser.
