# Tnux: what changed since the fork

Tnux is cmux with a stack of personal "hacks" layered on top. This page is the
running changelog, newest first. Everything here lives on `main` of the
cmux-hacks checkout; the bonsplit pieces live on the `tab-color` branch of
`martinmana808/bonsplit`.

## November 2026

- **ACTIVE is a card.** The top of the sidebar is one card, shaped like a
  workspace, holding every pane that is running, needs input, is unread or
  works in the background, grouped in that order and told apart by their
  icons (no headings). Its header opens the ACTIVE grid; its chevron folds it. The separate
  Running / Unread / In Background sections are gone. Clicking a row while the
  grid is open focuses that tile in place.
- **One set of colors.** The sidebar takes the terminal background (an
  inactive pane's color; Settings > Sidebar Appearance > Match Terminal
  Background, now on by default). Cards share one fill (since 2026-12-01; at
  first the selected card was filled halfway to the focused pane and the
  others outlined), and the focused
  pane's row is filled with the focused pane's own (darkest) background, its
  age gauge in the pane color like every other row.
  While the ACTIVE grid is open the Active card is the selected one. Pane
  names read bright in normal weight; status icons (and Unread's blue dot)
  live in the Active card, so workspace cards list plain rows; age gauges
  are a little larger, outlined in the pane color.
- **The darker background is the only focus mark.** The whole focused pane
  goes dark, its tab strip included (only the colored tab keeps its color).
  The outline, the strip painted in the pane color, the line under each tab
  strip and the blue selected-tab line are gone: the only lines left are the
  dividers between panes.
- **The pane focused at launch darkens too.** Its darkening was sent before
  its terminal existed and could get lost; it is sent again once the
  terminal is ready.
- **Pane colors back to what they were.** Colors are handed out in order at
  launch, and removing the outline changed that order, so every pane changed
  color. The order is restored.
- **Tnux Colors.** A new Settings section with a picker for every Tnux
  color: pane background, divider, focused pane background, sidebar
  background, workspace card, selected workspace card, focused pane row,
  workspace and pane titles, and the four status colors (Needs input,
  Running, Unread, In Background). Colors you do not pick follow the
  terminal theme as before; Reset goes back to it. A picked pane background
  replaces the theme's everywhere (terminals, sidebar, the focused pane's
  darkening).
- **Quiet sidebar cards.** Every card (Active and each workspace) has the
  same fill, a little darker than the sidebar, and no outline; the selected
  workspace is no longer filled differently. Hovering a card's title lights
  the whole card. The Active title lost its grid icon.
- **Switching apps keeps Unread.** An unread pane you are looking at stays
  unread when you go to another app or window (or lock the screen) and come
  back; it is read only when you move to another pane, prompt it or mark it
  read.
- **Zoom works inside ACTIVE.** Toggle Pane Zoom (Cmd+Shift+Enter) fills the
  grid with the tile you are in; again brings the grid back. The panes' own
  layouts are untouched.
- **Clicking a pane in another workspace lands on that pane.** Rows of the
  sidebar went to the right workspace but then its last focused pane took
  the focus back; now the pane you clicked keeps it.
- **Active card rows open ACTIVE.** Clicking a pane in the Active card opens
  the ACTIVE grid with you in that pane's tile, instead of taking you to its
  home workspace. Rows in workspace cards still go home.
- **Shift+Return no longer resets the age gauge.** Only a plain Return
  (a sent message or a command) counts as an action; Shift, Option, Control
  or Command + Return add a new line or do something else.
- **Install job waits for everyone but itself.** The Claude session that starts
  the swap no longer counts as busy, so the waiting mode finishes.
- **Unread, Running and Needs input mean one thing each.** The sidebar's
  status sections are now Needs input (Claude is blocked on you: a
  permission prompt, a question, a plan to approve), Running (a turn is in
  progress) and a new Unread section: a pane that finished while you were
  looking elsewhere (another pane, another app, screen locked), until you
  focus it. Unread rows get a blue dot and bold title; a collapsed workspace
  shows the dot before its title. Mark one read from its context menu, or
  all of them from the section's check button, the Panes menu or the
  palette ("Mark All Panes Read"). The list survives a restart.
- **Status is per pane.** cmux kept one agent status per workspace, so with
  several Claude panes in a workspace the last hook to fire painted all of
  them (one finishing made the others look idle, one asking made them all
  ring). Each pane now keeps its own status and lifecycle, and the sidebar
  updates the moment a hook fires instead of waiting for a title change.
- **The idle reminder is not "Needs input".** Claude's `idle_prompt`
  notification, a minute after a turn ends, used to flip every finished
  pane to Needs input. It now leaves the pane Idle (Unread if you have not
  seen it); the banner itself still follows your notification settings.
- **Moving a pane to another workspace keeps its status right.** Claude's
  hooks kept reporting to the workspace the session started in, so a moved
  pane stayed "Running" forever, and its Idle/Unread updates landed on
  whatever pane was focused back there (which then showed as Unread). Hooks
  now follow the pane: when the surface Claude was launched in and its live
  terminal agree, that pane wins and the saved session record is corrected.
  A pane row also no longer borrows the workspace-wide status written by
  another Claude, and a moved pane carries its own status with it.
- **No more "— Terminal".** Pane rows in the sidebar, the Panes menu and
  Recent Actions show just the folder when the pane has no title of its own.
  Names you gave (`miofi — FINALCUT`) stay.
- **No cmux update offers.** The updater only knows public cmux releases, and
  installing one would replace Tnux. Automatic checks, the "Update Available"
  pill and manual checks no longer contact it.
- **Darker focused pane.** The active pane's terminal background is 40 percent
  darker than the theme (it was 12, hard to notice).
- **Unread clears when you leave.** Focusing an unread pane no longer clears
  it on the spot; it is read when focus moves away, or sooner if you prompt it.
- **ACTIVE view.** A button at the top of the sidebar (a card since; also in the Panes menu
  and the palette) opens one temporary grid with every pane that needs input,
  is running or is unread, from all workspaces, evenly divided and labeled
  orange, yellow or blue. Panes do not move: you type right there, and a pane
  leaves the grid when it loses its status. One that finishes under your eyes
  stays, as Unread, until you leave it. Pressing the button again takes you
  back where you were; clicking a workspace or a pane row goes there instead.
  Split, close and arrange are off inside it (zoom works since 2026-11-30).
- **In Background.** A pane whose turn ended but left a background task or a
  scheduled wakeup running is no longer plain Idle: it gets its own gray
  section (and ACTIVE label), apart from Running. Unread wins until you read
  what it said.
- **A pane silenced by another pane's session.** A misrouted hook could leave a
  pane registered to another pane's Claude, and every status its own Claude
  sent was then ignored. Such leftovers are dropped on the next hook.
- **The focused pane darkens the first time too.** The first time a pane took
  the focus its darker background was sent but never painted.

## October 2026

- **Sidebar shows panes.** Each workspace row has a chevron; expanded, it
  lists its panes (identity dot, `folder — title`, status icon, a small age
  gauge). Collapsed is the default; the selected workspace shows just its
  focused pane as an Arc-style peek, so Cmd+[ never spills a long list open.
  "Needs input" and "Running" sections sit above the list. Footer controls,
  the Panes menu and the palette offer Expand/Collapse All, View All Panes
  (one flat list, workspace in muted text) and Sort by Last Prompted. All
  three choices persist.
- **Focus Back / Forward walk actions.** Cmd+[ and Cmd+] move through panes
  ordered by your last message or command, not by focus: a pane you only
  glanced at never enters the list, and from a pane you never acted in Cmd+[
  goes to the last place you wrote. "Recently Focused" became "Recent
  Actions" in the History menu and the palette (`folder — title - workspace`,
  "Last action 3 days ago").
- **Age gauge means "touched today".** Days run 05:00 to 05:00; the chip is
  full while no 05:00 boundary has passed since your last action, then steps
  down once a day on a log scale (1 day 74%, 3 days 49%, 6 days 28%, empty
  at 14). The truth comes from the Claude session transcript (your last
  message), so panes untouched since September read as such; a pane with no
  data draws empty, never full. Hover a chip for the exact date.
- **Arrange ends even.** The grid arrangement re-runs Equalize Splits once
  the layout has settled, so you no longer need Cmd+Ctrl+= afterwards.
- **Focused chip stays black.** On the focused pane's colored strip the
  title is black at every gauge level. Workspace colors are opt-in again
  (pick from the workspace context menu); auto-assigned ones are cleared once.
- **Gauge measures actions, not focus.** The chip fill now tracks the last
  Enter pressed in the pane (message sent, command run). The leading terminal
  icon is gone from chip tabs, and the focused pane's strip is a single
  side-to-side pill with the chip's radius.
- **Age gauge chips.** The tab chip's color fill shrinks from the right as the
  pane goes stale (log scale, full under 10 minutes, empty at 14 days); black
  text over the fill, tab-colored text past it, stroke at full width. Replaces
  the "4m / 2d" badge.
- **Pane search.** Cmd+P (Go to Workspace) lists every pane in every workspace
  and searches by title; entries read "folder - title" so a project name finds
  its panes (`app.commandPaletteSearchesAllSurfaces` in `cmux.json`).
- **Project folder everywhere.** Recently Focused rows, Panes menu entries and
  the switcher carry the pane's folder prefix, like the tab chips.
- **Repo and landing.** Source lives at github.com/martinmana808/tnux (full
  cmux history, `upstream` remote kept for merges); landing page at
  martinmana808.github.io/tnux; builds on the Releases page.
- **Renamed to Tnux.** The Release build is now `Tnux.app` (bundle id unchanged,
  so settings, sessions and sockets carry over). The install job moves the old
  "cmux Personal" bundle aside as `Tnux.previous.app`.
- **Arrange menu.** 1 to 4 columns, 1 to 4 rows, plus Equalize Splits.
- **Arrange shortcuts.** Cmd+Ctrl+1…9 arranges the workspace in N rows,
  Cmd+Option+1…9 in N columns. Both are rebindable in Settings and `cmux.json`
  (`arrangePanesRowsByNumber`, `arrangePanesColumnsByNumber`).
- **Panes menu.** Every pane across every window and workspace, with its agent
  status: 🔔 needs input, ⚡ running, 💤 idle. Needs-input and running panes are
  listed first; pick one to jump there.
- **History menu.** "Recently Closed" removed; "Recently Focused" grown from 10
  to 30 entries and listed pane first ("pane — workspace").
- **Workspace color dot.** A workspace with a color (picked from its context
  menu) shows it as a dot before its name as well as its selected highlight.
- **Grid arrangement.** `cmux arrange-panes --rows N | --columns N`, the
  `workspace.arrange_panes` socket method, and palette entries. Every surface
  keeps its own pane; panes fill in on-screen order; dividers equalize.
- **Focused pane look.** The focused pane's tab strip takes the tab color with
  black chrome; its terminal background goes 12 percent darker. A full-color
  background with a light palette was tried and rolled back (grays, whites and
  reds read badly on pastel).
- **Header buttons hidden.** `ui.surfaceTabBar.buttons: []` in `cmux.json`
  removes the four action icons so the tab title gets the whole header.
- **Help > Tnux: What Changed** opens this page.

## September 2026

- **Restart shuffle fixed.** Panes no longer swap Claude sessions and folders
  after a relaunch. Root cause: restore re-applied each pane's pre-relaunch tty
  name, and panes started by a resume launcher never corrected it, so hook
  routing and process detection attributed sessions to the wrong panes. Pane
  ttys now come from the live pty via Ghostty.
- **Layout backups.** Rolling, timestamped copies of the session snapshot under
  `Application Support/cmux/session-backups/<bundle-id>/` (every 5 minutes
  when changed; all for 3 hours, hourly for 3 days, daily for 30 days), plus
  History > Restore Layout From Backup….
- **Pane cycling.** Ctrl+Shift+Option+Right/Left focus the next/previous pane
  in layout order, wrapping, and a zoomed pane hands the zoom to the target.
- **Tab chips everywhere.** Every tab shows its identity color as a solid chip
  with black text, focused or not.
- **Pane aging.** Chips show time since last focus ("4m", "3h", "2d") and fade
  from full at 10 minutes to 45 percent at a day. Nothing is reordered; the
  times survive a relaunch.
- **Recently Focused in the command palette.** The last 15 focus targets with
  workspace and relative time.
- **Install job.** `scripts/hacks/swap-personal-app.py` waits for idle (or
  `--now`), reports true ttys, quits the app, repairs the saved layout, installs
  the new Release build at the same path, and relaunches.

## July 2026

- **Tab colors.** Each pane gets a stable pastel identity color (golden-ratio
  hue stepping) and a color-dot title prefix with the folder's last segment.

## Where things live

- Behaviour docs: `docs/pane-identity.md`, `docs/session-backups.md`.
- Shortcuts: Settings > Keyboard Shortcuts, or `shortcuts.bindings` in
  `~/.config/cmux/cmux.json`.
- Backups: `~/Library/Application Support/cmux/session-backups/`.
- Install log: `~/Library/Logs/cmux-swap.log`.
