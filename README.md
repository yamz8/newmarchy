# newmarchy

An Omarchy bar widget that turns each Omarchy release into a checklist, so
after an update you can tell what's new and know you've actually seen it.

![The newmarchy panel](preview.png)

- **Bar icon** for the release you're running: a circle that fills as you
  check items off, from empty to a full disc once you've seen everything.
  Hover it for the count. When you watch a release channel and it publishes a
  newer Omarchy package, a small accent dot sits at the top-right corner of the
  icon, distinct from the progress ring.
- **Click** to open the checklist. It follows the release notes: for 4.6
  that's the topics of the [omarchy.org post](https://omarchy.org/news/2026/12/omarchy-4-6/),
  in page order, with each new app and panel on a line of its own. The long
  lists under them (More hardware, More features, Fixes) sit collapsed
  underneath, readable but not counted.
- **Click an item** to read its full text, and **tick its box** once you've
  seen it. The text keeps the notes' shape: paragraphs apart, bullets on a
  hanging indent, the line that introduces a list as a small label over it,
  code blocks set in from a rule, and keys, commands and paths in the full
  foreground so they stand out from the prose.
- **Try it**: the ▶ button on a row opens the feature when there is
  something to open (the language picker, workspace layouts, Elsewhen, the
  Quake console, the background picker, a test notification), and ticks the
  item. On "Jade Horse joins the default themes" it switches your theme to
  Jade Horse; the theme menu (Super + Ctrl + Shift + Space) switches back.
- **Ticks itself** when it can see you've used something new (see below).
- **Right-click** the icon, or press the notes button, to open the notes the
  checklist came from.

## Install

```bash
omarchy plugin add https://github.com/yamz8/newmarchy.git --enable
```

Needs nothing beyond a standard Omarchy 4 install. It uses `curl` and `bash`
to fetch the notes, `bsdtar` (shipped with `libarchive`/`pacman`) when watching
a release channel, `jq` to detect what you've tried, and `hyprctl`,
`uwsm-app` and the `omarchy-*` commands for the Try buttons.

## Keys

| Key | Action |
| --- | --- |
| ↑ ↓ / j k | Move (the first press shows the cursor) |
| Space | Check or uncheck |
| Enter | Read the item's full text |
| t | Try it |
| a | Mark all seen, or clear them all |
| Esc | Close |

IPC, for a keybinding or a script:

```bash
omarchy-shell yamz8.newmarchy toggle
omarchy-shell yamz8.newmarchy unseen    # prints how many are unseen
omarchy-shell yamz8.newmarchy refresh
```

## Where the notes come from

The [GitHub releases](https://github.com/omacom/omarchy/releases) of
`omacom/omarchy`, fetched over HTTPS when the shell starts and when the panel
opens (at most once every ten minutes). There is no background polling. Each
response is capped at 4 MiB and every title and description is bounded.
Titles are rendered as plain text. An expanded item's prose is Qt StyledText,
built only after every character from the network has been escaped; the one
tag in it is the color newmarchy puts around code.

A stable release such as v4.5.0 is a short summary on GitHub with a link to
its post on omarchy.org. When the release links to
`https://omarchy.org/news/<year>/<month>/<slug>/`, newmarchy reads that page
once and builds the checklist from it: each `<h2>` topic written as prose is
an item, and a topic that is only a list is a collapsed section, except
"Changed defaults and hotkeys", which is counted. A topic with `<h3>`
subheadings, as "New Omarchy apps" has in 4.6, becomes one item per
subheading. A topic whose paragraphs each open on a bold name, as "New
panels" does (**Displays.** …, **Power.** …), becomes one item per name in
the same place; whatever follows the last name keeps the topic's title as an
item of its own, so nothing on the page is dropped.

Without such a link, or if the page can't be read, it falls back to GitHub.
When a final release has less to check off than its last release candidate,
the candidate's notes are used. The notes button's tooltip says where the
list came from.

The installed version is read locally with `omarchy-version`, once an hour
and whenever the panel opens, so the icon follows an update without a shell
restart.

## Watching a release channel

Newmarchy can optionally watch an Omarchy package channel (**Off**, **Stable**,
**RC**, or **Edge**; defaults to **Off**) independently of the machine's active
update channel — for example, staying on Stable while watching RC. Set it from
the **Watch channel** control inside the panel or via the `watchChannel` option
on the `yamz8.newmarchy` entry in `~/.config/omarchy/shell.json`.

- **Source of truth**: `bin/newmarchy-channel` fetches the watched channel's
  official pacman package index over HTTPS for the machine's architecture
  (`https://pkgs.omarchy.org/<channel>/<arch>/omarchy.db`, capped at 4 MiB) and
  reads the published `omarchy` package version (`omarchy-dev` on Edge, matching
  `omarchy-channel-set` and `omarchy-version`). Versions are ordered with
  pacman's version comparison (`alpm_pkg_vercmp`). A GitHub release
  announcement alone never triggers the badge.
- **Schedule and resilience**: while watching is enabled, the channel is
  checked at shell startup, every 30 minutes, on panel open (when older than
  10 minutes), and on manual refresh (the panel's refresh button or
  `omarchy-shell yamz8.newmarchy refresh`). When set to **Off**, no channel
  requests or timers run. Transient fetch failures keep the last successful
  version and timestamp while showing that the latest check failed; an
  unavailable channel without a prior check is shown as unavailable rather than
  up to date.
- **Badge and acknowledgement**: when the watched channel publishes a package
  newer than the installed version and it has not been acknowledged, the bar
  icon shows a small accent dot at its top-right corner and the panel shows a
  **Mark seen** button. Acknowledgements are saved per channel across restarts.
  The badge reappears if a newer version (or package revision) is published on
  that channel, and clears automatically when the installed version catches up
  or watching is turned off.
- **Read-only**: watching a channel never switches the system's update channel,
  never refreshes `/var/lib/pacman`, and never installs packages. The badge is
  only a notification.

## What it can tell you've tried

`bin/newmarchy-detect` checks local state, read-only and offline, when the
shell starts, when the panel opens, and once an hour. For 4.6.0 it ticks:

| Item | Signal |
| --- | --- |
| Local models for your agents | `omarchy models status` lists a text model that is set up |
| Icon sets in your theme’s colors | an icon set has been picked (`icons.name` exists) |
| Folio for files | Folio has a settings file |
| Omaview for pictures, video, and music | Omaview has saved playback positions |
| Plain for config files | Plain has a settings file, or it is the default editor |
| Fantasi makes your images, videos, and music ideas come to life | Fantasi has a settings file |
| Flowtunes makes music | Flowtunes has a settings file |
| Fingerprint setup in one panel | `pam_fprintd` is in sudo's PAM stack |
| Google Chrome is the new default browser | `omarchy-default-browser` says `chrome` |
| Themes that move | the current theme has a live background loop |

For 4.5.0:

| Item | Signal |
| --- | --- |
| 50 languages and 5 input methods | `omarchy-language` is not `en` |
| Floating workspaces with a dock | a workspace layout file says `floating` |
| Agent upgrades | the `special:qconsole` workspace (the Quake console) exists |
| Hype, Signed, Disktree, Monologue, Gliff | that app has a config or state directory |
| Elsewhen | Elsewhen has cities of your own in the bar |
| Video backgrounds and theme intros | the current background is a video file |
| Jade Horse joins the default themes | Jade Horse or Starship is the current theme |

The ▶ on an app's line shows only when that app is installed. Each item is
ticked by detection at most once. If you untick it, it stays
unticked. Items ticked this way say so under their title.

The try commands and signals are written by hand per release in
`Features.js`, keyed by item title; `tests/features.test.mjs` checks every
one against copies of the omarchy.org posts (and the 4.5 rc3 notes) in
`tests/fixtures/`.

## State

What you've checked off is kept in `~/.local/state/newmarchy/seen.json`,
keyed by release tag. Per-channel watch acknowledgements are kept in
`~/.local/state/newmarchy/watch.json`. Delete the files to start over.

## Remove

```bash
omarchy plugin remove yamz8.newmarchy
rm -rf ~/.local/state/newmarchy
```

## Development

```bash
omarchy plugin validate .
node --test tests/*.mjs
```

All parsing lives in `Newmarchy.js` and the per-release knowledge in
`Features.js`; the tests run both under `node:vm`.

## License

MIT
