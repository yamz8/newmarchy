# Changelog

## 1.9.3 — 2026-12-28

- Updating within minutes of a release could leave the panel on the previous
  release's notes, because GitHub's list didn't have the new one yet. It now
  looks again as soon as the installed version changes, then after 1 minute,
  doubling up to 30, until the release is listed.
- Count the Fixes of a patch release when there are 10 or fewer. 4.6.3 has
  one Improvement and 4 Fixes, and only the Improvement was shown. Longer
  lists, such as 4.6.1's, still sit collapsed.

## 1.9.2 — 2026-12-23

- A topic too long to show whole ends on a full line and says how many more
  are in the release notes. No release so far has one; 4.6.2's longest topic
  has 19 lines.

## 1.9.1 — 2026-12-23

- Opening an item scrolls its text into view. A row near the bottom of the
  panel used to open mostly out of sight.
- Down and Up (or j and k) scroll through an open item taller than the panel
  before moving to the next one, instead of jumping past the rest of it.
- A topic row shows how many changes it holds ("Desktop and shell · 19").
- The scrollbar stays in sight whenever there is more to read.

## 1.9.0 — 2026-12-23

- Support Omarchy 4.6.2. Its notes group the fixes by topic, with no
  Improvements or Fixes sections, so all 84 lines were counted. A long patch
  release like that is now an item per topic (10 for 4.6.2), with the
  topic's lines inside.
- Try buttons for 4.6.2: Power, Displays, and the theme picker.
- Strip credits in the middle of a line ("Support X by @a in #1, and load
  Y by @b in #2") and lists where each name has its own pull request.

## 1.8.1 — 2026-12-19

- Retry the release notes and the omarchy.org post when a fetch fails,
  after 1 minute and then doubling up to 30 minutes. The fetch at login
  often runs before the network is up, and the bar showed an empty circle
  until the panel was opened. The hourly check now fetches too, and so
  does the moment NetworkManager reports the internet is reachable.
- Hide the bar widget once every item of the release is seen. It comes
  back with the next release's notes, and stays while its panel is open.
- A Read all button in the panel's header marks every item seen, for
  those who use the mouse. It's disabled once everything is seen.
- Brighter text where there is something to read: the lists under the
  collapsed sections (More hardware, More features, Fixes) and the full
  text of an expanded item. Both were in the same dim gray as captions and
  ticked titles, which was hard to read on a dark theme.

## 1.8.0 — 2026-12-10

- Support Omarchy 4.6.1. A patch release with Improvements and Fixes counts
  its Improvements (12 for 4.6.1) and keeps the Fixes collapsed under the
  checklist, readable but not counted, as 4.6's post does. It used to count
  all 54 lines.
- Try buttons for 4.6.1: the hidden game cursor opens Game Vibes, the new
  theme previews open the theme picker, and the updated manual opens it.
- Strip credits that list their pull requests with a closing "and"
  ("in #690, #692, and #712") or sit in parentheses
  ("(omacom/omarchy-pkgs#5089)"). Seven 4.6.1 lines kept them.

## 1.7.6 — 2026-12-07

- Down (or j) on the last item scrolls to the end of the panel, so the
  collapsed sections under the checklist can be reached from the keyboard.

## 1.7.5 — 2026-12-06

- Drop the "Ticked because you've used it" line. An item detection ticks
  now shows its description like any other.

## 1.7.4 — 2026-12-06

- Drop the comma left behind when the notes credit a line after one
  ("…says, by @dhh in #19659"); 12 of the 4.6 post's lines ended in one.
- Find the release you run on a release candidate (4.6.0rc1-1 is
  v4.6.0-rc1) and on the edge channel (4.6.0.r12.g1a2b3c-1 is v4.6.0).
- Read the state file before writing it, so a tick made by detection at
  startup can no longer overwrite the ticks you made.

## 1.7.3 — 2026-12-06

- Offer the fingerprint setup only where Omarchy finds a reader, and start
  it through Omarchy's own setup command. Opening the panel begins the
  setup, so it should not be one click away on a machine without a reader.
## 1.7.2 — 2026-12-06

- Auto-tick more of 4.6, as 4.5 does: Plain and Flowtunes (so every new app
  can tick itself), a local text model, a picked icon set, Chrome as the
  default browser, a fingerprint set up, and a theme with a live background.
- Add Try buttons for the fingerprint panel, the browser, and the theme
  picker.
## 1.7.1 — 2026-12-06

- Keep the text that follows the last named item in a topic. It becomes a
  row under the topic's title: "New panels" in 4.6 (per-monitor display
  settings, the camera panel and more) and "Five new default apps" in 4.5
  (the apps no longer installed). It used to be dropped.
- Name the 4.6 panels "Displays" and "Power", without the trailing period.
- Test 4.6 against a copy of the real omarchy.org post.
## 1.7.0 — 2026-12-05

- Load the Omarchy 4.6 announcement by following the release link's actual
  destination. Its link label still names the 4.5 announcement.
- Give the 4.6 apps their own checklist entries. Add Try buttons for the
  apps, agents, dock, icons, and system panels. Auto-tick Folio, Omaview,
  and Fantasi when their local usage files exist.
- Include changed defaults and hotkeys in the 4.6 checklist and keep the
  full list of fixes in its collapsed section.
- Use the shell's theme colors for the checklist and its progress indicator.

## 1.6.2 — 2026-11-13

- An item's full text keeps the structure of the notes instead of running
  together as one block: paragraphs are spaced apart, bullets hang, the line
  that introduces a list ("Some shortcuts moved:") is a small label over it,
  and code blocks are set in from a rule. The Homebrew line in "Omarchy on
  Apple Silicon", which was dropped before, now shows.
- Keys, commands and paths are drawn in the foreground against the dim prose,
  and a short key chord such as Super + Ctrl + Alt + E no longer breaks
  across lines. A sentence that lists key bindings, like the new defaults
  under "Changed hotkeys", is shown as a list.

## 1.6.1 — 2026-11-12

- The bar icon is a font glyph, a circle that fills in eighths, so it takes
  the bar's own size, weight, and centring like every other icon. The drawn
  ring and its accent dot are gone; the panel header keeps its ring.

## 1.6.0 — 2026-11-11

- "Five new default apps" is split into its apps, Hype, Signed, Disktree,
  Monologue, Gliff, and Elsewhen, each a line of its own in the topic's place,
  as the post writes them. Each has its own ▶, shown when the app is
  installed, and its own detection.
- The made-up "Highlights" heading is gone; the post puts none over its
  topics. Earlier ticks are kept.

## 1.5.1 — 2026-11-11

- ▶ on "Jade Horse joins the default themes" switches to Jade Horse instead
  of opening the theme picker.

## 1.5.0 — 2026-11-11

- The bar icon is the panel's progress ring, in the bar's colour, with an
  accent dot while anything is unseen. The number badge is gone; the count
  is in the tooltip.

## 1.4.1 — 2026-11-11

- The Try tooltips and the test notifications are translatable strings in
  `i18n/en.json`, not English written into `Features.js`.
- `preview.png` for the marketplace listing.
- The README says what the plugin uses (all part of Omarchy 4) and runs the
  whole test suite.

## 1.4.0 — 2026-11-11

- The checklist follows the release's post on omarchy.org when the GitHub
  release links to one, as stable v4.5.0 does: the post's 17 topics, in page
  order. Before, it used the v4.5.0-rc3 notes, which miss what changed
  after rc3 (Apple Silicon, captive portals, Microsoft 365, Superwhisper,
  agent upgrades, Liftoff).
- More features, Security, and Fixes sit collapsed under the checklist,
  read-only and not counted.
- The notes button opens the page the list came from.
- Try buttons and detection are mapped to the post's headings.
- Credits that name a commit ("in omacom/omarchy-iso@716bc15") are stripped.
- Ticks made against the rc3 titles don't carry over; detection ticks
  again what it can see you've used.

## 1.3.1 — 2026-11-09

- Cleaner header: the title is the release ("Omarchy 4.5.0"), the meta
  line is just the progress ("8 of 20 seen", "All caught up"), and a
  progress ring in the theme accent replaces the NEW glyph.
- One header action: release notes, as an accent-tinted square like the
  Agents panel. Mark all seen moved off the header and stays on the `a`
  key.

## 1.3.0 — 2026-11-07

- Panel rebuilt on the same pieces as Omarchy's built-in panels: a
  "What's new" hero with icon actions, section headings for breaking
  changes and highlights, cursor rows with a MultiSelect-style checkbox, a
  dim caption line, and a ▶ action for Try it. 380 wide, like Dropbox.
- The cursor appears on hover or the first arrow key, as in the built-ins.

## 1.2.1 — 2026-11-07

- Smaller panel: 420 wide instead of 600, a shorter list, tighter rows, and
  a one-line header with icon buttons for Mark all seen and Release notes.

## 1.2.0 — 2026-11-07

- Slimmer panel: one list of the release's breaking changes and highlights.
  The folded Features / Improvements / Fixes sections, the release browser,
  the progress row, and the footer are gone; the count moved into the header.
- Try buttons appear only on the row under the mouse or cursor.
- Items ticked by detection show a round check instead of a caption.
- `a` marks everything seen, or clears it.

## 1.1.0 — 2026-11-05

- Try it buttons on 4.5.0 items that have something to open; pressing one
  opens the feature and ticks the item.
- Items tick themselves when a local, read-only check sees the feature has
  been used: language, floating workspaces, Quake console, Elsewhen, video
  backgrounds, the new apps, the new themes.

## 1.0.0 — 2026-11-05

- First release: a bar badge and checklist of the breaking changes and
  highlights of the installed Omarchy release, with older releases a click
  away and progress saved per release.
