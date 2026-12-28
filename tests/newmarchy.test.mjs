import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const source = readFileSync(new URL("../Newmarchy.js", import.meta.url), "utf8")
const context = vm.createContext({ Array, Error, JSON, Math, Number, String, encodeURIComponent, parseInt })
vm.runInContext(source, context)
const N = context

// vm objects come from another realm, so compare through JSON.
const plain = (value) => JSON.parse(JSON.stringify(value))

const rcBody = `> **Release candidate.** Expect bugs.

Install on new machines with the ISO:

**x86_64:**

- Download: [https://iso.omarchy.org/x.iso](https://iso.omarchy.org/x.iso)
- SHA256: abc

## Highlights

### Add Omarchy in 50 languages

Pick a language under _Setup > Language_ or run \`omarchy language <code>\`.

![demo.gif](https://example.invalid/demo.gif)

### Add floating workspaces with a dock

\`Super + L\` now cycles layouts.

## Breaking changes

**The boot menu stays out of the way now.** Limine waits 1 second.

**Some shortcuts moved:**

- Calculator: \`Super + Ctrl + Q\` is now \`Super + Shift + Q\`.
- Nightlight no longer has a shortcut.

## Features

- Add Japanese input methods by @dhh in #14433
- Add a Flexoki Light intro by @yamz8 in #15315
- Fix TUXEDO drivers by @bastidotnet in omacom/omarchy-pkgs#1244
- Add 11 more agents by @dhh, @sorenmat, @omarchybot in #14040
`

const finalBody = `Omarchy 4.5 is out.

Release notes: https://omarchy.org/news/2026/11/omarchy-4-5/`

const patchBody = `This patch release fixes things.

## Fixes

- Fix updates stopping at the OpenClaw migration by @spencerbull in #14212

**Full Changelog**: https://github.com/omacom/omarchy/compare/v4.0.5...v4.0.6

## If you installed OpenClaw yourself
If \`~/.local/bin/openclaw\` is your own install, run:
\`\`\`bash
mv ~/.local/bin/openclaw ~/.local/bin/openclaw.mine
\`\`\`
`

function release(tag, body, extra = {}) {
  return {
    tag_name: tag,
    name: tag,
    prerelease: /-rc\d*$/.test(tag),
    draft: false,
    published_at: "2026-11-05T05:36:53Z",
    html_url: `https://github.com/omacom/omarchy/releases/tag/${tag}`,
    body,
    ...extra
  }
}

const feed = JSON.stringify([
  release("v4.5.0", finalBody),
  release("v4.5.0-rc3", rcBody),
  release("v4.5.0-rc2", "## Fixes\n\n- Old\n"),
  release("v4.0.6", patchBody)
])

test("baseVersion reads pacman, tag, and dev forms", () => {
  assert.equal(N.baseVersion("4.5.0-3"), "4.5.0")
  assert.equal(N.baseVersion("v4.0.6"), "4.0.6")
  assert.equal(N.baseVersion("4.5.0"), "4.5.0")
  assert.equal(N.baseVersion("dev (abc1234)"), "")
  assert.equal(N.baseVersion(""), "")
})

test("the preamble and install sections are skipped", () => {
  const titles = plain(N.parseNotes(rcBody)).map((s) => s.title)
  assert.deepEqual(titles, ["Breaking changes", "Highlights", "Features"])
})

test("breaking changes are moved first and marked", () => {
  const [first] = plain(N.parseNotes(rcBody))
  assert.equal(first.title, "Breaking changes")
  assert.equal(first.breaking, true)
  assert.equal(first.key, true)
})

test("### headings become items and their prose becomes detail", () => {
  const highlights = plain(N.parseNotes(rcBody)).find((s) => s.title === "Highlights")
  assert.deepEqual(highlights.items.map((i) => i.title), ["Add Omarchy in 50 languages", "Add floating workspaces with a dock"])
  assert.equal(highlights.items[0].detail, "Pick a language under Setup > Language or run omarchy language <code>.")
  assert.equal(highlights.items[1].detail, "Super + L now cycles layouts.")
})

test("a bold lead owns the bullets after it", () => {
  const breaking = plain(N.parseNotes(rcBody))[0]
  assert.deepEqual(breaking.items.map((i) => i.title), ["The boot menu stays out of the way now", "Some shortcuts moved"])
  assert.equal(breaking.items[0].detail, "Limine waits 1 second.")
  assert.equal(
    breaking.items[1].detail,
    "• Calculator: Super + Ctrl + Q is now Super + Shift + Q.\n• Nightlight no longer has a shortcut."
  )
})

test("plain bullets become items with attribution stripped", () => {
  const features = plain(N.parseNotes(rcBody)).find((s) => s.title === "Features")
  assert.deepEqual(features.items.map((i) => i.title), [
    "Add Japanese input methods",
    "Add a Flexoki Light intro",
    "Fix TUXEDO drivers",
    "Add 11 more agents"
  ])
})

test("a section with only prose becomes a single item, code included", () => {
  const sections = plain(N.parseNotes(patchBody))
  assert.deepEqual(sections.map((s) => s.title), ["Fixes", "If you installed OpenClaw yourself"])
  const own = sections[1].items
  assert.equal(own.length, 1)
  assert.equal(own[0].title, "If you installed OpenClaw yourself")
  assert.match(own[0].detail, /mv ~\/\.local\/bin\/openclaw/)
})

test("the Full Changelog line is not an item", () => {
  const fixes = plain(N.parseNotes(patchBody))[0]
  assert.equal(fixes.items.length, 1)
})

test("markup-shaped input stays inert text", () => {
  const sections = plain(N.parseNotes('## Features\n\n- <img src="https://example.invalid/t"> Tracker\n- **Bold** and [link](https://x.invalid)\n'))
  const titles = sections[0].items.map((i) => i.title)
  assert.deepEqual(titles, ["Tracker", "Bold and link"])
  for (const title of titles) assert.doesNotMatch(title, /</)
})

test("titles and details are bounded", () => {
  const long = "x".repeat(10000)
  const [section] = plain(N.parseNotes(`## Features\n\n### ${long}\n\n${long}\n`))
  assert.ok(section.items[0].title.length <= N.MAX_TITLE)
  assert.ok(section.items[0].detail.length <= N.MAX_DETAIL)
})

test("item count is capped", () => {
  const body = "## Fixes\n\n" + Array.from({ length: 2000 }, (_, i) => `- Fix ${i}`).join("\n")
  assert.equal(N.countItems(N.parseNotes(body)), N.MAX_ITEMS)
})

test("parseReleases drops drafts and bad tags and pins URLs to the repo", () => {
  const raw = JSON.stringify([
    release("v1.0.0", "", { html_url: "https://evil.invalid/x" }),
    release("v0.9.0", "", { draft: true }),
    release("../etc", ""),
    release("v0.8.0", "")
  ])
  const releases = plain(N.parseReleases(raw))
  assert.deepEqual(releases.map((r) => r.tag), ["v1.0.0", "v0.8.0"])
  assert.equal(releases[0].url, "https://github.com/omacom/omarchy/releases/tag/v1.0.0")
  assert.equal(releases[0].published, "2026-11-05")
})

test("parseReleases surfaces an API error message", () => {
  assert.throws(() => N.parseReleases(JSON.stringify({ message: "API rate limit exceeded" })), /rate limit/)
})

test("a thin final release borrows its newest release candidate's notes", () => {
  const notes = plain(N.notesFor(N.parseReleases(feed), "v4.5.0"))
  assert.equal(notes.tag, "v4.5.0")
  assert.equal(notes.sourceTag, "v4.5.0-rc3")
  assert.equal(notes.sections[0].title, "Breaking changes")
})

test("a full final release keeps its own notes", () => {
  const notes = plain(N.notesFor(N.parseReleases(feed), "v4.0.6"))
  assert.equal(notes.sourceTag, "v4.0.6")
})

test("defaultTag picks the installed version, else the newest final", () => {
  const releases = N.parseReleases(feed)
  assert.equal(N.defaultTag(releases, "4.0.6-1"), "v4.0.6")
  assert.equal(N.defaultTag(releases, "4.5.0-3"), "v4.5.0")
  assert.equal(N.defaultTag(releases, "dev (abc)"), "v4.5.0")
  assert.equal(N.defaultTag(releases, "9.9.9-1"), "v4.5.0")
})

test("the badge counts key sections only when the release has them", () => {
  const releases = N.parseReleases(feed)
  const big = N.notesFor(releases, "v4.5.0")
  assert.equal(N.unseenCount(big, {}), 4) // 2 breaking + 2 highlights, not the 4 features
  const patch = N.notesFor(releases, "v4.0.6")
  assert.equal(N.unseenCount(patch, {}), 2)
})

test("checking items off lowers the count and survives a round trip", () => {
  const notes = N.notesFor(N.parseReleases(feed), "v4.5.0")
  const ids = notes.sections[0].items.map((i) => i.id)
  let seen = N.setSeen({}, "v4.5.0", ids, true)
  assert.equal(N.unseenCount(notes, seen), 2)
  seen = N.parseSeen(N.serializeSeen(seen))
  assert.equal(N.unseenCount(notes, seen), 2)
  seen = N.setSeen(seen, "v4.5.0", [ids[0]], false)
  assert.equal(N.unseenCount(notes, seen), 3)
})

test("setSeen does not mutate its input", () => {
  const before = { "v1.0.0": ["abc"] }
  N.setSeen(before, "v1.0.0", ["def"], true)
  assert.deepEqual(before, { "v1.0.0": ["abc"] })
})

test("item ids are stable across parses and distinct across sections", () => {
  const a = plain(N.parseNotes(rcBody))
  const b = plain(N.parseNotes(rcBody))
  assert.deepEqual(a.map((s) => s.items.map((i) => i.id)), b.map((s) => s.items.map((i) => i.id)))
  assert.notEqual(N.itemId("Features", "X"), N.itemId("Fixes", "X"))
})

test("parseSeen rejects junk", () => {
  assert.deepEqual(plain(N.parseSeen("not json")), {})
  assert.deepEqual(plain(N.parseSeen("[1,2]")), {})
  assert.deepEqual(plain(N.parseSeen(JSON.stringify({ "v1.0.0": ["abc", "ZZZ", "abc"], "../x": ["abc"], v2: "no" }))), { "v1.0.0": ["abc"] })
})


test("the checklist is breaking changes and highlights, breaking first", () => {
  const notes = N.notesFor(N.parseReleases(feed), "v4.5.0")
  const items = plain(N.checklist(notes))
  assert.deepEqual(items.map((i) => [i.title, i.breaking]), [
    ["The boot menu stays out of the way now", true],
    ["Some shortcuts moved", true],
    ["Add Omarchy in 50 languages", false],
    ["Add floating workspaces with a dock", false]
  ])
})

test("a release without highlights lists everything it has", () => {
  const notes = N.notesFor(N.parseReleases(feed), "v4.0.6")
  assert.equal(N.checklist(notes).length, 2)
})

test("progress counts what the checklist shows", () => {
  const notes = N.notesFor(N.parseReleases(feed), "v4.5.0")
  assert.deepEqual(plain(N.progress(notes, {})), { done: 0, total: 4 })
  const seen = N.setSeen({}, "v4.5.0", [notes.sections[0].items[0].id], true)
  assert.deepEqual(plain(N.progress(notes, seen)), { done: 1, total: 4 })
  assert.deepEqual(plain(N.progress(null, {})), { done: 0, total: 0 })
})

// The omarchy.org post that the stable v4.5.0 release links to.
const page = readFileSync(new URL("./fixtures/omarchy-4-5.html", import.meta.url), "utf8")

test("a stable release's omarchy.org link is found, and only that shape of link", () => {
  const stable = { tag: "v4.5.0", prerelease: false, body: finalBody }
  assert.equal(N.newsUrlFor(stable), "https://omarchy.org/news/2026/11/omarchy-4-5/")
  assert.equal(N.newsUrlFor({ ...stable, prerelease: true }), "")
  assert.equal(N.newsUrlFor({ ...stable, body: "See https://omarchy.org.evil.invalid/news/2026/11/x/" }), "")
  assert.equal(N.newsUrlFor({ ...stable, body: "See https://omarchy.org/news/../../etc/" }), "")
  assert.equal(N.newsUrlFor({ ...stable, body: "Notes: https://omarchy.org/news/2026/11/omarchy-4-5" }), "https://omarchy.org/news/2026/11/omarchy-4-5/")
})

test("4.6 follows the official destination and shows subtopics and hotkeys", () => {
  const body = "[Release notes: https://omarchy.org/news/2026/11/omarchy-4-5/](https://omarchy.org/news/2026/12/omarchy-4-6/)"
  const releases = N.parseReleases(JSON.stringify([{ tag_name: "v4.6.0", body }]))
  const tag = N.defaultTag(releases, "4.6.0-1")
  const url = N.newsUrlFor(N.findRelease(releases, tag))
  assert.equal(url, "https://omarchy.org/news/2026/12/omarchy-4-6/")
  assert.equal(N.newsUrlFor({ body: "[Notes](https://omarchy.org.evil.invalid/news/2026/12/omarchy-4-6/)" }), "")
  const html = readFileSync(new URL("./fixtures/omarchy-4-6.html", import.meta.url), "utf8")
  const notes = N.withNews(N.notesFor(releases, tag), N.parseNewsPage(html), url)
  assert.equal(notes.tag, "v4.6.0")
  const items = plain(N.checklist(notes))
  assert.deepEqual(items.map((item) => item.title), [
    "Local models for your agents",
    "Fortnite, Secure Boot, and no more BIOS",
    "NVIDIA RTX Spark and DGX Spark",
    "A dock on every workspace",
    "Tiling, refined",
    "Icon sets in your theme’s colors",
    "Folio for files",
    "Omaview for pictures, video, and music",
    "Plain for config files",
    "Fantasi makes your images, videos, and music ideas come to life",
    "Flowtunes makes music",
    "Game Vibes",
    "A new login and boot",
    "Fingerprint setup in one panel",
    "Installations that can match an F1 pitstop",
    "Omarchy China",
    "Google Chrome is the new default browser",
    "Themes that move",
    "Displays", "Power", "New panels",
    "Faster everywhere",
    "Snapdragon laptops",
    "Changed defaults and hotkeys",
    "Apple Silicon improvements"
  ])
  const byTitle = Object.fromEntries(items.map((item) => [item.title, item]))
  // A topic that opens on prose is not split by the bold names inside it.
  assert.match(byTitle["Fortnite, Secure Boot, and no more BIOS"].detail, /A new bootloader\./)
  // Each app under "New Omarchy apps" has its own subheading and keeps all its paragraphs.
  assert.equal(byTitle["Folio for files"].blocks.length, 3)
  assert.match(byTitle["Folio for files"].detail, /^Folio is Omarchy’s own file manager/)
  // What follows the last named panel stays, under the topic's own title.
  assert.ok(!byTitle["Power"].detail.includes("monitors.lua"))
  assert.match(byTitle["New panels"].detail, /monitors\.lua/)
  assert.match(byTitle["New panels"].detail, /camera panel/)
  assert.match(byTitle["Changed defaults and hotkeys"].detail, /Touchpad gestures are on by default/)
  assert.deepEqual(plain(N.moreSections(notes).map((section) => [section.title, section.items.length])), [
    ["More hardware", 8], ["More features", 27], ["Fixes", 56]
  ])
})

test("the omarchy.org post follows the page: its topics, then its lists", () => {
  const sections = plain(N.parseNewsPage(page))
  assert.deepEqual(sections.map((s) => [s.title, s.key, s.items.length]), [
    ["", true, 23],
    ["More features", false, 29],
    ["Security", false, 13],
    ["Fixes", false, 215]
  ])
  const topics = sections[0].items.map((i) => i.title)
  assert.equal(topics[0], "Floating workspaces with a dock")
  assert.equal(topics[22], "Changed hotkeys")
  assert.ok(topics.includes("Omarchy on Apple Silicon"))
})

test("a topic of named apps lists each app in its place", () => {
  const items = plain(N.parseNewsPage(page))[0].items
  const topics = items.map((i) => i.title)
  assert.deepEqual(topics.slice(4, 13), [
    "Sign in to captive Wi-Fi portals",
    "Hype", "Signed", "Disktree", "Monologue", "Gliff", "Elsewhen",
    "Five new default apps",
    "Microsoft 365"
  ])
  const hype = items.find((i) => i.title === "Hype")
  assert.match(hype.detail, /^Hype makes presentations from a single Markdown file/)
  assert.ok(!hype.detail.includes("Signed"))
  const elsewhen = items.find((i) => i.title === "Elsewhen").detail
  assert.match(elsewhen, /^And there’s Elsewhen, a world clock/)
  // What follows the last app is about the topic, so it keeps the topic's title.
  assert.ok(!elsewhen.includes("OBS Studio"))
  assert.match(items.find((i) => i.title === "Five new default apps").detail, /no longer ship OBS Studio/)
})

test("one bold name in a topic does not split it, and ids keep their old key", () => {
  const one = plain(N.parseNewsPage('<article><h2>Tools</h2><p><strong>Hype</strong> is new.</p><p>More text.</p></article>'))
  assert.deepEqual(one[0].items.map((i) => i.title), ["Tools"])
  const two = plain(N.parseNewsPage('<article><h2>Apps</h2><p><strong>A</strong> one.</p><p>And <strong>B</strong> two.</p></article>'))
  assert.deepEqual(two[0].items.map((i) => i.title), ["A", "B"])
  const topic = plain(N.parseNewsPage(page))[0].items[0]
  assert.equal(topic.id, plain(N.itemId("Highlights", "Floating workspaces with a dock")))
})

test("a topic's lists stay under the line that introduces them", () => {
  const hotkeys = plain(N.parseNewsPage(page))[0].items.find((i) => i.title === "Changed hotkeys")
  const lines = hotkeys.detail.split("\n")
  assert.equal(lines[0], "Some shortcuts moved:")
  assert.match(lines[1], /^• Calculator: Super \+ Ctrl \+ Q is now Super \+ Shift \+ Q\.$/)
  assert.ok(lines.indexOf("Notification shortcuts changed:") > 1)
})

test("list items lose their credits, commits included", () => {
  for (const section of plain(N.parseNewsPage(page)).slice(1))
    for (const item of section.items) assert.doesNotMatch(item.title, / by @|#\d|@[0-9a-f]{7}/, item.title)
  assert.equal(N.stripAttribution("Fix boot entries by @emirb in omacom/omarchy-iso@716bc15"), "Fix boot entries")
  assert.equal(N.stripAttribution("Update translations by @ryanrhughes in 2550970"), "Update translations")
  assert.equal(N.stripAttribution("Fix the logo in defaced"), "Fix the logo in defaced")
})

test("page text is plain: tags stripped before entities are decoded", () => {
  const html = '<article><h2>A &lt;b&gt;bold&lt;/b&gt; &amp; <i>new</i> thing</h2><p>It&rsquo;s here &#x2014; <img src="x"> now.</p></article>'
  const [section] = plain(N.parseNewsPage(html))
  assert.equal(section.items[0].title, "A <b>bold</b> & new thing")
  assert.equal(section.items[0].detail, "It’s here — now.")
})

// Code markers, shown as ⟦ ⟧ so the expectations can be read.
const shown = (text) => text.replace(//g, "⟦").replace(//g, "⟧")
const blockList = (item) => item.blocks.map((b) => [b.kind + (b.depth ? "1" : ""), shown(b.text)])

test("the post's topics keep their paragraphs, lists and code as blocks", () => {
  const items = plain(N.parseNewsPage(page))[0].items
  const hotkeys = items.find((i) => i.title === "Changed hotkeys")
  const kinds = blockList(hotkeys)
  assert.deepEqual(kinds[0], ["lead", "Some shortcuts moved:"])
  assert.deepEqual(kinds[1], ["li", "Calculator: ⟦Super + Ctrl + Q⟧ is now ⟦Super + Shift + Q⟧."])
  assert.deepEqual(kinds.filter(([kind]) => kind === "lead").map(([, text]) => text), [
    "Some shortcuts moved:",
    "Notification shortcuts changed:",
    "A few keys work differently:",
    "New defaults that could collide with bindings of your own:"
  ])
  // The closing sentence of key bindings becomes a list of its own.
  assert.deepEqual(kinds.at(-1), ["li", "holding ⟦Right Alt⟧ for push-to-talk dictation"])
  assert.ok(kinds.some(([kind, text]) => kind === "li" && text === "⟦Super + A⟧ (select all)"))

  const mac = items.find((i) => i.title === "Omarchy on Apple Silicon")
  assert.deepEqual(blockList(mac).map(([kind]) => kind), ["p", "pre", "p", "p"])
  assert.equal(mac.blocks[1].text, "brew install omacom/mac/omarchy")

  for (const item of items) {
    assert.equal(item.detail, N.blocksText(item.blocks).slice(0, N.MAX_DETAIL))
    for (const block of item.blocks) assert.doesNotMatch(block.plain, /[]/)
  }
})

test("GitHub's markdown keeps its code spans, fences and nesting as blocks", () => {
  const highlights = plain(N.parseNotes(rcBody)).find((s) => s.title === "Highlights")
  assert.deepEqual(blockList(highlights.items[1]), [["p", "⟦Super + L⟧ now cycles layouts."]])
  const breaking = plain(N.parseNotes(rcBody))[0]
  assert.deepEqual(blockList(breaking.items[1]), [
    ["li", "Calculator: ⟦Super + Ctrl + Q⟧ is now ⟦Super + Shift + Q⟧."],
    ["li", "Nightlight no longer has a shortcut."]
  ])
  const [section] = plain(N.parseNotes("## Notes\n\n### Moved\n\nRun this:\n\n```\nmv a b\n  mv c d\n```\n\n- outer\n  - inner\n"))
  assert.deepEqual(blockList(section.items[0]), [["p", "Run this:"], ["pre", "mv a b\n  mv c d"]])
  const [tail] = plain(N.parseNotes("## Notes\n\n**Lead.** Text.\n\n- outer\n  - inner\n"))
  assert.deepEqual(blockList(tail.items[0]), [["p", "Text."], ["li", "outer"], ["li", "inner"]])
})

test("a sentence with a colon and commas stays a paragraph unless it lists code", () => {
  const prose = '<article><h2>Note</h2><p>Three things: speed, polish, and care for detail.</p></article>'
  assert.deepEqual(blockList(plain(N.parseNewsPage(prose))[0].items[0]), [["p", "Three things: speed, polish, and care for detail."]])
  const keys = '<article><h2>Keys</h2><p>New: <code>A</code> (one, two), <code>B</code>, <code>C</code>, and <code>D</code>.</p></article>'
  assert.deepEqual(blockList(plain(N.parseNewsPage(keys))[0].items[0]), [
    ["lead", "New:"], ["li", "⟦A⟧ (one, two)"], ["li", "⟦B⟧"], ["li", "⟦C⟧"], ["li", "⟦D⟧"]
  ])
})

test("downloaded text cannot forge a code span", () => {
  const html = '<article><h2>X</h2><p>a b c &#xE000;d&#57345; <code>e</code></p></article>'
  const [item] = plain(N.parseNewsPage(html))[0].items
  assert.equal(shown(item.blocks[0].text), "a b c d ⟦e⟧")
  const [section] = plain(N.parseNotes("## Notes\n\n### T\n\nx y `z`\n"))
  assert.equal(shown(section.items[0].blocks[0].text), "x y ⟦z⟧")
})

test("styled text escapes everything and adds only the code color", () => {
  const text = 'Run <img src="x"> & Super + L, then a "long" command that goes past thirty-two chars'
  assert.equal(
    N.styledText(text, "#e0e0e0"),
    'Run &lt;img src=&quot;x&quot;&gt; &amp; <font color="#e0e0e0">Super&nbsp;+&nbsp;L</font>, then ' +
      '<font color="#e0e0e0">a &quot;long&quot; command that goes past thirty-two chars</font>'
  )
  // A color that is not plain hex is never written into a tag.
  assert.equal(N.styledText("<b>", '"><img src=x>'), "&lt;b&gt;")
  // Unbalanced markers still give balanced tags.
  assert.equal(N.styledText("a b", "#ffffff"), 'a <font color="#ffffff">b</font>')
  assert.equal(N.styledText("a b", "#ffffff"), "a b")
})

test("a page without an article gives nothing, and the notes stay as they were", () => {
  assert.deepEqual(plain(N.parseNewsPage("<html><h2>X</h2><p>y</p></html>")), [])
  const notes = N.notesFor(N.parseReleases(feed), "v4.5.0")
  assert.equal(N.withNews(notes, [], "https://omarchy.org/news/2026/11/x/"), notes)
})

test("with the post read, the checklist and the link follow it", () => {
  const notes = N.withNews(N.notesFor(N.parseReleases(feed), "v4.5.0"), N.parseNewsPage(page), "https://omarchy.org/news/2026/11/omarchy-4-5/")
  assert.equal(notes.sourceUrl, "https://omarchy.org/news/2026/11/omarchy-4-5/")
  assert.equal(notes.sourceLabel, "omarchy.org")
  assert.deepEqual(plain(N.progress(notes, {})), { done: 0, total: 23 })
  assert.deepEqual(plain(N.moreSections(notes)).map((s) => [s.title, s.items.length]), [
    ["More features", 29],
    ["Security", 13],
    ["Fixes", 215]
  ])
})

test("without the post, the link is to the notes the list came from", () => {
  const notes = N.notesFor(N.parseReleases(feed), "v4.5.0")
  assert.equal(notes.sourceUrl, "https://github.com/omacom/omarchy/releases/tag/v4.5.0-rc3")
  assert.equal(notes.sourceLabel, "v4.5.0-rc3")
})

test("attribution after a comma takes the comma with it", () => {
  assert.equal(N.stripAttribution("Translate what omarchy update says, by @dhh in #19659 and #19649"), "Translate what omarchy update says")
  assert.equal(N.stripAttribution("Fix the dock, in #123"), "Fix the dock")
  // A comma inside the sentence stays.
  assert.equal(N.stripAttribution("Add Notion, WeChat and more by @a in #1"), "Add Notion, WeChat and more")
  const html = readFileSync(new URL("./fixtures/omarchy-4-6.html", import.meta.url), "utf8")
  const titles = N.parseNewsPage(html).flatMap((section) => section.items.map((item) => item.title))
  assert.deepEqual(plain(titles.filter((title) => /[,;]$/.test(title))), [])
})

test("attribution that lists refs with a closing \"and\" or sits in parentheses is stripped", () => {
  // From the v4.6.1 notes.
  assert.equal(N.stripAttribution("Ship reproducible release ISOs by @emirb in omacom/omarchy-iso#690, #692, #700, #711, and #712"), "Ship reproducible release ISOs")
  assert.equal(N.stripAttribution("Find Raspberry Pi 5 USB ports by @hegjon and @birkskyum in omacom/omarchy-iso#687 and #717"), "Find Raspberry Pi 5 USB ports")
  assert.equal(N.stripAttribution("Fix Cua Hyprland plugin compatibility on 4.6.1 stable (omacom/omarchy-pkgs#5089)"), "Fix Cua Hyprland plugin compatibility on 4.6.1 stable")
  assert.equal(N.stripAttribution("Fix hard-freezes in omarchy-mac 0.2.13-4 (omacom/omarchy-mac-pkgs#258)"), "Fix hard-freezes in omarchy-mac 0.2.13-4")
  // A parenthesis that is not a ref stays, and so does "and" inside a sentence.
  assert.equal(N.stripAttribution("Update graphics packages (mesa-aurora, and fex-emu)"), "Update graphics packages (mesa-aurora, and fex-emu)")
  assert.equal(N.stripAttribution("Speed up installs, and boot by @a in #1, #2, and #3"), "Speed up installs, and boot")
})

test("a release candidate and the edge channel find their own release", () => {
  const releases = N.parseReleases(JSON.stringify([
    { tag_name: "v4.6.0", body: "x" },
    { tag_name: "v4.6.0-rc2", prerelease: true, body: "x" },
    { tag_name: "v4.6.0-rc1", prerelease: true, body: "x" },
    { tag_name: "v4.5.0", body: "x" }
  ]))
  assert.equal(N.defaultTag(releases, "4.6.0rc1-1"), "v4.6.0-rc1")
  assert.equal(N.defaultTag(releases, "4.6.0.rc2-1"), "v4.6.0-rc2")
  assert.equal(N.defaultTag(releases, "4.6.0-rc2"), "v4.6.0-rc2")
  // A candidate that is gone from the list falls back to its final release.
  assert.equal(N.defaultTag(releases, "4.6.0rc9-1"), "v4.6.0")
  assert.equal(N.defaultTag(releases, "4.5.0.r12.g1a2b3c4-1"), "v4.5.0")
  assert.equal(N.baseVersion("4.6.0.r12.g1a2b3c4-1"), "4.6.0")
})

test("a patch release counts its Improvements and collapses its Fixes", () => {
  const body = readFileSync(new URL("./fixtures/v4.6.1.md", import.meta.url), "utf8")
  const notes = { tag: "v4.6.1", sections: N.parseNotes(body) }
  const items = N.checklist(notes)
  assert.equal(items.length, 12)
  assert.ok(items.every((item) => item.section === "Improvements"))
  const more = N.moreSections(notes)
  assert.deepEqual(plain(more.map((section) => section.title)), ["Fixes"])
  assert.ok(more[0].items.length > 30)
  // Nothing of the credits is left in a title.
  const titles = notes.sections.flatMap((section) => section.items.map((item) => item.title))
  assert.deepEqual(plain(titles.filter((title) => /@|#\d|\bby…?$/.test(title))), [])
})

test("a patch release with a few Fixes counts them too", () => {
  const body = readFileSync(new URL("./fixtures/v4.6.3.md", import.meta.url), "utf8")
  const notes = { tag: "v4.6.3", sections: N.parseNotes(body) }
  const items = N.checklist(notes)
  assert.deepEqual(plain(items.map((item) => item.section)), ["Improvements", "Fixes", "Fixes", "Fixes", "Fixes"])
  assert.deepEqual(plain(N.moreSections(notes)), [])
  assert.deepEqual(plain(items.filter((item) => /@|#\d|\bby…?$/.test(item.title))), [])

  const withFixes = (count) => ({ tag: "v9.0.1", sections: N.parseNotes(`## Improvements\n\n- Add a\n\n## Fixes\n\n${Array.from({ length: count }, (_, i) => `- Fix ${i}`).join("\n")}\n`) })
  assert.equal(N.checklist(withFixes(10)).length, 11)
  assert.equal(N.checklist(withFixes(11)).length, 1)
})

test("an installed release GitHub doesn't list yet is waited for", () => {
  const list = (...tags) => N.parseReleases(JSON.stringify(tags.map((tag) => ({ tag_name: tag, prerelease: tag.includes("-"), body: "x" }))))
  const before = list("v4.6.2", "v4.6.1")
  // Until it is listed the panel has only the previous release to show.
  assert.equal(N.defaultTag(before, "4.6.3-1"), "v4.6.2")
  assert.equal(N.awaitingRelease(before, "4.6.3-1"), true)
  assert.equal(N.awaitingRelease(list("v4.6.3", "v4.6.2"), "4.6.3-1"), false)
  assert.equal(N.awaitingRelease(list("v4.9.0"), "4.10.0-1"), true)
  // A candidate is waited for by its own tag.
  assert.equal(N.awaitingRelease(before, "4.7.0rc1-1"), true)
  assert.equal(N.awaitingRelease(list("v4.7.0-rc1", "v4.6.2"), "4.7.0rc1-1"), false)
  // Too old for the list, a dev checkout, or nothing fetched or read yet.
  assert.equal(N.awaitingRelease(before, "4.0.1-1"), false)
  assert.equal(N.awaitingRelease(before, "dev (abc)"), false)
  assert.equal(N.awaitingRelease(before, ""), false)
  assert.equal(N.awaitingRelease([], "4.6.3-1"), false)
})

test("a release that is only fixes still lists them", () => {
  const notes = { tag: "v9.0.1", sections: N.parseNotes("## Fixes\n\n- Fix a\n- Fix b\n") }
  assert.equal(N.checklist(notes).length, 2)
  assert.deepEqual(plain(N.moreSections(notes)), [])
})

test("a long patch release grouped by topic is one item per topic", () => {
  const body = readFileSync(new URL("./fixtures/v4.6.2.md", import.meta.url), "utf8")
  const notes = N.notesFor(N.parseReleases(JSON.stringify([{ tag_name: "v4.6.2", body }])), "v4.6.2")
  const items = N.checklist(notes)
  assert.deepEqual(plain(items.map((item) => item.title)), [
    "New hardware", "Sleep, power, and battery", "Displays and graphics", "Networking",
    "Memory and responsiveness", "Desktop and shell", "Themes", "Updates and installs",
    "Command line", "Kernel, packages, and ISO"
  ])
  assert.deepEqual(plain(N.moreSections(notes)), [])
  assert.deepEqual(plain(items.map((item) => item.count)), [8, 14, 4, 7, 6, 19, 3, 10, 8, 5])
  // Every line of the notes is in its topic, whole and without credits.
  const lines = items.flatMap((item) => item.blocks)
  assert.equal(lines.length, N.countItems(N.parseNotes(body)))
  assert.deepEqual(plain(lines.filter((line) => /@|#\d|…$/.test(line.plain))), [])
})

test("a topic too long to show whole keeps full lines and counts the rest", () => {
  const section = (title, count, text) => `## ${title}\n\n${Array.from({ length: count }, (_, i) => `- ${text} ${i}`).join("\n")}\n`
  const body = [section("Many", 80, "Change"), section("Wide", 40, "x".repeat(190)), section("Few", 3, "Change")].join("\n")
  const [many, wide, few] = plain(N.foldTopics(N.parseNotes(body))[0].items)
  assert.deepEqual([many.count, many.blocks.length, many.hidden], [80, 60, 20])
  assert.equal(wide.blocks.length + wide.hidden, 40)
  assert.ok(wide.hidden > 0 && wide.detail.length <= 4000)
  assert.deepEqual(wide.blocks.filter((block) => block.plain.endsWith("…")), [])
  assert.deepEqual([few.count, few.hidden], [3, 0])
})

test("a short topical release, or one with Fixes, is not folded", () => {
  const bullets = (count) => Array.from({ length: count }, (_, i) => `- Change ${i}`).join("\n")
  const titles = (body) => plain(N.foldTopics(N.parseNotes(body)).map((section) => section.title))
  assert.deepEqual(titles(`## A\n\n${bullets(5)}\n\n## B\n\n${bullets(5)}\n\n## C\n\n${bullets(5)}\n`), ["A", "B", "C"])
  assert.deepEqual(titles(`## A\n\n${bullets(20)}\n\n## B\n\n${bullets(20)}\n\n## Fixes\n\n${bullets(20)}\n`), ["A", "B", "Fixes"])
})

test("credits in the middle of a line are stripped", () => {
  // From the v4.6.2 notes.
  assert.equal(N.stripAttribution("Give the local user access to Intel NPUs by @dhh in #21605, and to the Qualcomm Hexagon NPU by @abdelkareemkobo in #21464"), "Give the local user access to Intel NPUs, and to the Qualcomm Hexagon NPU")
  assert.equal(N.stripAttribution("Restart the shell reliably over SSH by @AnPod in #21743, @surim0n in #12983, and @birkskyum in #22819"), "Restart the shell reliably over SSH")
  assert.equal(N.stripAttribution("Check once, by @emirb in #23121, and tell a failure apart by @a-b in #22422"), "Check once, and tell a failure apart")
  // A name without a ref is part of the sentence.
  assert.equal(N.stripAttribution("Show posts by @dhh, and others"), "Show posts by @dhh, and others")
})
