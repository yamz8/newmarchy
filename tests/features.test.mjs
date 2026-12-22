import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const context = vm.createContext({ Array, Error, JSON, Math, Number, String, encodeURIComponent, parseInt })
vm.runInContext(readFileSync(new URL("../Newmarchy.js", import.meta.url), "utf8"), context)
vm.runInContext(readFileSync(new URL("../Features.js", import.meta.url), "utf8"), context)
const N = context
const plain = (value) => JSON.parse(JSON.stringify(value))

// The real v4.5.0-rc3 notes, which v4.5.0 borrows.
const body = readFileSync(new URL("./fixtures/v4.5.0-rc3.md", import.meta.url), "utf8")
const notes = { tag: "v4.5.0", sections: N.parseNotes(body) }
const titles = notes.sections.flatMap((section) => section.items.map((item) => item.title))

// The 4.5 post on omarchy.org, which the stable release links to.
const page = readFileSync(new URL("./fixtures/omarchy-4-5.html", import.meta.url), "utf8")
const news = { tag: "v4.5.0", sections: N.parseNewsPage(page) }
const newsTitles = news.sections.flatMap((section) => section.items.map((item) => item.title))
const news46 = {
  tag: "v4.6.0",
  sections: N.parseNewsPage(readFileSync(new URL("./fixtures/omarchy-4-6.html", import.meta.url), "utf8"))
}

test("every mapped feature names a real item in the omarchy.org post or the rc3 notes", () => {
  for (const title of Object.keys(N.FEATURES["4.5.0"]))
    assert.ok(titles.includes(title) || newsTitles.includes(title), `no item titled "${title}"`)
})

test("the omarchy.org checklist keeps its Try buttons and detection", () => {
  const mapped = newsTitles.filter((title) => N.featureFor("v4.5.0", title))
  assert.equal(mapped.length, 14)
  const ids = plain(N.detectedIds(news, ["quake", "floating", "hype", "gliff"]))
  const byId = Object.fromEntries(news.sections.flatMap((s) => s.items.map((i) => [i.id, i.title])))
  assert.deepEqual(ids.map((id) => byId[id]).sort(), ["Agent upgrades", "Floating workspaces with a dock", "Gliff", "Hype"])
})

test("each new app's Try is offered only once the app is found installed", () => {
  const hype = N.featureFor("v4.5.0", "Hype")
  assert.equal(N.canTry(hype, []), false)
  assert.equal(N.canTry(hype, ["has-signed"]), false)
  assert.equal(N.canTry(hype, ["has-hype"]), true)
  assert.equal(N.canTry(N.featureFor("v4.5.0", "Agent upgrades"), []), true)
  assert.equal(N.canTry(null, ["has-hype"]), false)
  assert.deepEqual(plain(N.parseSignals("has-gliff gliff has-nothing")), ["has-gliff", "gliff"])
})

test("4.6 maps Try buttons and usage signals to the official checklist", () => {
  const checklist = N.checklist(news46)
  for (const title of Object.keys(N.FEATURES["4.6.0"]))
    assert.ok(checklist.some((item) => item.title === title), `no item titled "${title}"`)
  const folio = N.featureFor(news46.tag, "Folio for files")
  assert.equal(N.canTry(folio, ["folio"]), false)
  assert.equal(N.canTry(folio, ["has-folio"]), true)
  const ids = N.detectedIds(news46, N.parseSignals("folio omaview fantasi has-flowtunes has-plain"))
  assert.deepEqual(plain(checklist.filter((item) => ids.includes(item.id)).map((item) => item.title)), [
    "Folio for files", "Omaview for pictures, video, and music",
    "Fantasi makes your images, videos, and music ideas come to life"
  ])
})

test("4.6 ticks each item from its own signal, as 4.5 does", () => {
  const checklist = N.checklist(news46)
  const ticked = (signals) => plain(checklist.filter((item) => N.detectedIds(news46, N.parseSignals(signals)).includes(item.id)).map((item) => item.title))
  assert.deepEqual(ticked("plain"), ["Plain for config files"])
  assert.deepEqual(ticked("flowtunes"), ["Flowtunes makes music"])
  assert.deepEqual(ticked("local-model"), ["Local models for your agents"])
  assert.deepEqual(ticked("icon-set"), ["Icon sets in your theme’s colors"])
  assert.deepEqual(ticked("chrome"), ["Google Chrome is the new default browser"])
  assert.deepEqual(ticked("fingerprint"), ["Fingerprint setup in one panel"])
  assert.deepEqual(ticked("moving-theme"), ["Themes that move"])
  // The fingerprint setup is offered only where a reader is found.
  const fingerprint = N.featureFor(news46.tag, "Fingerprint setup in one panel")
  assert.equal(N.canTry(fingerprint, []), false)
  assert.equal(N.canTry(fingerprint, ["has-fingerprint"]), true)
  // Every app row in 4.6 can tick itself, as every app row in 4.5 can.
  for (const title of ["Folio for files", "Omaview for pictures, video, and music", "Plain for config files",
    "Fantasi makes your images, videos, and music ideas come to life", "Flowtunes makes music"])
    assert.ok(N.featureFor(news46.tag, title).signal, `${title} has no signal`)
})

const strings = JSON.parse(readFileSync(new URL("../i18n/en.json", import.meta.url), "utf8"))

test("every feature command is a fixed argv of plain or translated strings", () => {
  for (const [title, feature] of Object.values(N.FEATURES).flatMap((release) => Object.entries(release))) {
    assert.ok(Array.isArray(feature.try) && feature.try.length > 0, title)
    for (const arg of feature.try) {
      if (typeof arg === "string") continue
      assert.deepEqual(Object.keys(arg), ["t"], title)
      assert.equal(typeof strings[arg.t], "string", `${title}: missing string ${arg.t}`)
    }
    assert.equal(typeof strings[feature.tryLabel], "string", `${title}: missing label ${feature.tryLabel}`)
    if (feature.signal) assert.ok(N.SIGNALS.includes(feature.signal), `${title}: unknown signal ${feature.signal}`)
    if (feature.needs) assert.ok(N.SIGNALS.includes(feature.needs), `${title}: unknown requirement ${feature.needs}`)
  }
})

test("features are matched by release, not by later ones", () => {
  assert.ok(N.featureFor("v4.5.0", "Add a Quake-style terminal console"))
  assert.equal(N.featureFor("v4.0.6", "Add a Quake-style terminal console"), null)
  assert.equal(N.featureFor("v4.5.0", "No such item"), null)
  assert.equal(N.featureFor("v4.5.0-rc3", "Add a Quake-style terminal console"), null)
})

test("parseSignals keeps known words only, once each", () => {
  assert.deepEqual(plain(N.parseSignals("quake\nelsewhen\nquake\nrm -rf /\n<b>x</b>\n")), ["quake", "elsewhen"])
  assert.deepEqual(plain(N.parseSignals("")), [])
})

test("detected signals map to the right items", () => {
  const ids = plain(N.detectedIds(notes, ["quake", "new-apps"]))
  const byId = Object.fromEntries(notes.sections.flatMap((s) => s.items.map((i) => [i.id, i.title])))
  assert.deepEqual(ids.map((id) => byId[id]).sort(), [
    "Add Hype, Signed, Disktree, and Monologue as default apps",
    "Add a Quake-style terminal console"
  ])
})

test("detection ticks an item once and leaves a later untick alone", () => {
  const ids = N.detectedIds(notes, ["quake"])
  let { seen, ticked } = N.applyDetected({}, "v4.5.0", ids)
  assert.equal(ticked.length, 1)
  assert.ok(N.isSeen(seen, "v4.5.0", ids[0]))
  assert.ok(N.wasAutoTicked(seen, "v4.5.0", ids[0]))

  seen = N.setSeen(seen, "v4.5.0", [ids[0]], false) // you untick it
  const again = N.applyDetected(seen, "v4.5.0", ids)
  assert.equal(again.ticked.length, 0)
  assert.equal(N.isSeen(again.seen, "v4.5.0", ids[0]), false)
})

test("the auto-tick record survives the state file round trip", () => {
  const ids = N.detectedIds(notes, ["elsewhen"])
  const { seen } = N.applyDetected({}, "v4.5.0", ids)
  const reread = N.parseSeen(N.serializeSeen(seen))
  assert.ok(N.wasAutoTicked(reread, "v4.5.0", ids[0]))
})

test("the real 4.5.0 notes give 4 breaking changes and 16 highlights", () => {
  assert.deepEqual(plain(N.progress(notes, {})), { done: 0, total: 20 })
  assert.deepEqual(plain(notes.sections.slice(0, 2).map((s) => [s.title, s.items.length])), [
    ["Breaking changes", 4],
    ["Highlights", 16]
  ])
})

test("tryArgv fills translated arguments and leaves the rest alone", () => {
  const argv = plain(N.tryArgv(N.FEATURES["4.5.0"]["Notifications, rebuilt"], (key) => strings[key]))
  assert.deepEqual(argv, ["omarchy-notification-send", "-g", "󰎔", strings["try.cardTitle"], strings["try.cardBody"]])
  assert.deepEqual(plain(N.tryArgv(N.FEATURES["4.5.0"]["Agent upgrades"], () => "x")), plain(N.FEATURES["4.5.0"]["Agent upgrades"].try))
})

test("4.6.1 maps Try buttons to items in its GitHub notes", () => {
  const patch = { tag: "v4.6.1", sections: N.parseNotes(readFileSync(new URL("./fixtures/v4.6.1.md", import.meta.url), "utf8")) }
  const titles = N.checklist(patch).map((item) => item.title)
  for (const title of Object.keys(N.FEATURES["4.6.1"])) {
    assert.ok(titles.includes(title), `${title} is not a counted 4.6.1 item`)
    assert.ok(strings[N.FEATURES["4.6.1"][title].tryLabel], `${title} has no label`)
  }
  assert.equal(N.featureFor("v4.6.0", "Update the manual to match Omarchy 4.6"), null)
})

test("4.6.2 maps Try buttons to topics in its GitHub notes", () => {
  const body = readFileSync(new URL("./fixtures/v4.6.2.md", import.meta.url), "utf8")
  const notes = N.notesFor(N.parseReleases(JSON.stringify([{ tag_name: "v4.6.2", body }])), "v4.6.2")
  const titles = N.checklist(notes).map((item) => item.title)
  for (const title of Object.keys(N.FEATURES["4.6.2"])) {
    assert.ok(titles.includes(title), `${title} is not a counted 4.6.2 item`)
    assert.ok(strings[N.FEATURES["4.6.2"][title].tryLabel], `${title} has no label`)
  }
})
