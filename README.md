<h1 align="center">Tnux</h1>
<p align="center">A <a href="https://github.com/manaflow-ai/cmux">cmux</a> fork for running many projects and many agents at once, with a bird's-eye view of all of them.</p>
<p align="center"><a href="https://martinmana808.github.io/tnux/">Landing</a> · <a href="https://github.com/martinmana808/tnux/releases">Download</a> · <a href="docs/tnux-changes.md">What changed</a></p>

Tnux is for people who work on many projects with many agents at the same time, across different subjects (one workspace each), and need to see it all at once: organize the panes, get notifications that mean something, and read the whole situation from the sidebar at a glance.

It started as cmux, the Ghostty-based macOS terminal with vertical tabs and agent notifications, and went through many stages on top of it.

## What it adds

| Area | What you get |
| --- | --- |
| ACTIVE | One card at the top of the sidebar, and one temporary grid, with every pane from every workspace that is running, needs input, is unread or works in the background. Type right in it; `⌘⇧↩` zooms a tile. Nothing moves: close it and every pane is home. |
| Smart statuses | Per pane, not per workspace. **Needs input**: the agent is blocked on you. **Running**: a turn is in progress. **Unread**: it finished while you looked elsewhere, and stays so until you move to another pane (switching apps doesn't count; it survives restarts). **In Background**: the agent is waiting on its own background work, not on you. |
| Sidebar at a glance | Workspace cards with their panes, each with an age gauge; collapsed cards show status icons before the name. The focused pane's row takes the focused pane's background. View all panes, sort by last prompted. |
| One focus mark | The focused pane (terminal and tab strip) goes darker; the only lines left are the dividers between panes. |
| Pane identity and aging | Every pane gets a stable color and a `folder — title` chip. The chip is a gauge: full means you acted in the pane today (days run 05:00 to 05:00), empty after two weeks. Backfilled from the Claude transcript. Shift+Return doesn't count, a sent message does. |
| Tnux Colors | Settings › Tnux Colors: pick pane, divider, focused pane, sidebar, card, title and status colors. Anything you don't pick follows your terminal theme. |
| History by actions | `⌘[` / `⌘]` and Recent Actions walk panes by your last message or command, never by a stray click. |
| Restart that restores | Panes keep their sessions and folders across relaunches; rolling layout backups every 5 minutes, with History › Restore Layout From Backup…. |
| Grid layouts | Arrange menu (1–4 rows/columns), `⌘⌃1…9` rows, `⌘⌥1…9` columns, `cmux arrange-panes --rows 3`. |
| Pane search | `⌘P` lists every pane across workspaces, searchable by folder or title. |

Details: [docs/tnux-changes.md](docs/tnux-changes.md), [docs/pane-identity.md](docs/pane-identity.md), [docs/session-backups.md](docs/session-backups.md).

## Install

Grab `Tnux.zip` from the [Releases](https://github.com/martinmana808/tnux/releases) page, unzip, and move `Tnux.app` to `/Applications`. Builds are ad-hoc signed (Apple Silicon, macOS 14+); on first launch right-click › Open, or:

```sh
xattr -dr com.apple.quarantine /Applications/Tnux.app
```

Tnux has its own bundle id, so it installs next to cmux without touching cmux's settings or sessions; the `cmux` CLI works with either.

## Build

```sh
./scripts/setup.sh
xcodebuild -project cmux.xcodeproj -scheme cmux -configuration Release \
  -destination 'platform=macOS' -disableAutomaticPackageResolution build
```

The product is `Tnux.app`. `scripts/hacks/swap-personal-app.py --daemon --now` installs a fresh build over a running one: it quits the app, repairs the saved layout, swaps the bundle (keeping the old one as `Tnux.previous.app`) and relaunches.

## Layout of this repo

Same as upstream cmux (see [docs/README-cmux-upstream.md](docs/README-cmux-upstream.md)); Tnux-specific code lives mostly in `Sources/ActivePanes*.swift`, `Sources/SidebarPanes*.swift`, `Sources/TnuxColors.swift`, `Sources/Workspace+PanelLifecycle.swift`, `Sources/cmuxApp+HistoryMenu.swift`, and the `tab-color` branch of the [bonsplit fork](https://github.com/martinmana808/bonsplit) vendored at `vendor/bonsplit`. `upstream` is the cmux remote for merging updates.

## Credits

Tnux is built on [cmux](https://github.com/manaflow-ai/cmux) by manaflow-ai, which is built on [Ghostty](https://ghostty.org).
