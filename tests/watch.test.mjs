import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

const source = readFileSync(new URL("../Newmarchy.js", import.meta.url), "utf8")
const context = vm.createContext({ Array, Error, JSON, Math, Number, String, encodeURIComponent, parseInt })
vm.runInContext(source, context)
const N = context
const plain = (value) => JSON.parse(JSON.stringify(value))
const strings = JSON.parse(readFileSync(new URL("../i18n/en.json", import.meta.url), "utf8"))
const channelScript = new URL("../bin/newmarchy-channel", import.meta.url).pathname

let hasVercmp = false
try {
  execFileSync("vercmp", ["1.0-1", "1.0-1"], { encoding: "utf8" })
  hasVercmp = true
} catch {
  hasVercmp = false
}

function systemVercmp(a, b) {
  const out = execFileSync("vercmp", [a, b], { encoding: "utf8" }).trim()
  const n = Number(out)
  return n < 0 ? -1 : n > 0 ? 1 : 0
}

test("watch channel normalization defaults to off and maps packages and endpoints", () => {
  assert.equal(N.normalizeWatchChannel(undefined), "off")
  assert.equal(N.normalizeWatchChannel(""), "off")
  assert.equal(N.normalizeWatchChannel("Off"), "off")
  assert.equal(N.normalizeWatchChannel("Stable"), "stable")
  assert.equal(N.normalizeWatchChannel("RC"), "rc")
  assert.equal(N.normalizeWatchChannel("Edge"), "edge")
  assert.equal(N.normalizeWatchChannel("  rc  "), "rc")
  assert.equal(N.normalizeWatchChannel("beta"), "off")
  assert.equal(N.normalizeWatchChannel("../rc"), "off")

  assert.equal(N.watchChannelOption("off"), "Off")
  assert.equal(N.watchChannelOption("stable"), "Stable")
  assert.equal(N.watchChannelOption("rc"), "RC")
  assert.equal(N.watchChannelOption("edge"), "Edge")

  assert.equal(N.watchPackageName("off"), "")
  assert.equal(N.watchPackageName("stable"), "omarchy")
  assert.equal(N.watchPackageName("rc"), "omarchy")
  assert.equal(N.watchPackageName("edge"), "omarchy-dev")

  assert.equal(N.watchIndexUrl("stable", "x86_64"), "https://pkgs.omarchy.org/stable/x86_64/omarchy.db")
  assert.equal(N.watchIndexUrl("rc", "aarch64"), "https://pkgs.omarchy.org/rc/aarch64/omarchy.db")
  assert.equal(N.watchIndexUrl("edge", "x86_64"), "https://pkgs.omarchy.org/edge/x86_64/omarchy.db")
  assert.equal(N.watchIndexUrl("off", "x86_64"), "")
  assert.equal(N.watchIndexUrl("rc", "../etc"), "")
  assert.equal(N.watchIndexUrl("rc", ""), "")
})

test("compareVersions follows pacman ordering across stable releases, RCs, edge builds, epochs, and pkgrels", () => {
  const pairs = [
    // Equal versions
    ["4.5.0-3", "4.5.0-3", 0],
    ["4.5.0-1", "4.5.00-1", 0],
    ["0:4.5.0-1", "4.5.0-1", 0],
    ["4.5.0-1", "4.5.0", 0],

    // Stable releases
    ["4.6.0-1", "4.5.0-3", 1],
    ["4.10.0-1", "4.2.0-1", 1],
    ["4.5.1-1", "4.5.0-9", 1],
    ["4.5.0-3", "4.6.0-1", -1],

    // Release candidates vs stable and vs each other
    ["4.6.0rc1-1", "4.5.0-99", 1],
    ["4.6.0rc2-1", "4.6.0rc1-1", 1],
    ["4.6.0rc3-1", "4.6.0rc2-1", 1],
    ["4.6.0rc10-1", "4.6.0rc2-1", 1],
    ["4.6.0-1", "4.6.0rc1-1", 1],
    ["4.6.0-1", "4.6.0rc3-1", 1],
    ["4.6.0rc3-1", "4.6.0-1", -1],
    ["4.6.0beta1-1", "4.6.0rc1-1", -1],

    // Package revisions (pkgrel)
    ["4.5.0-4", "4.5.0-3", 1],
    ["4.5.0-10", "4.5.0-2", 1],
    ["4.6.0rc3-2", "4.6.0rc3-1", 1],
    ["4.5.0-1.1", "4.5.0-1", 1],
    ["4.5.0-1.10", "4.5.0-1.2", 1],
    ["4.5.0-1", "4.5.0-1.0", -1],

    // Edge VCS builds
    ["4.6.0.r8832.gdfe16c2-1", "4.5.0-3", 1],
    ["4.6.0.r8832.gdfe16c2-1", "4.6.0rc3-1", 1],
    ["4.6.0.r8832.gdfe16c2-1", "4.6.0.r8797.g4d0085b-1", 1],
    ["4.6.0.r8832.gdfe16c2-1", "4.6.0-1", 1],
    ["4.6.1-1", "4.6.0.r8832.gdfe16c2-1", 1],

    // Epochs and separator/alpha edge cases
    ["1:4.0.0-1", "5.0.0-1", 1],
    ["4.5.0a-1", "4.5.0-1", -1],
    ["4.5.0.a-1", "4.5.0-1", 1],
    ["4.5.0_rc1-1", "4.5.0-1", 1],
    ["4.6.0rc1-1", "4.6.0.rc1-1", -1],
    ["4.5.0.", "4.5.0.a", 1],
    ["4.5.0..1", "4.5.0.1", 1]
  ]

  for (const [a, b, expected] of pairs) {
    assert.equal(N.compareVersions(a, b), expected, `compareVersions(${a}, ${b})`)
    assert.equal(N.compareVersions(b, a), expected === 0 ? 0 : -expected, `antisymmetry(${b}, ${a})`)
    if (hasVercmp) {
      assert.equal(N.compareVersions(a, b), systemVercmp(a, b), `matches system vercmp(${a}, ${b})`)
    }
  }
})

test("parsePackageDesc validates package name, version, and rejects markup or wrong packages", () => {
  const rcDesc = `%FILENAME%
omarchy-4.6.0rc3-1-x86_64.pkg.tar.zst

%NAME%
omarchy

%VERSION%
4.6.0rc3-1

%ARCH%
x86_64

%BUILDDATE%
1796225246
`
  assert.deepEqual(plain(N.parsePackageDesc(rcDesc, "omarchy")), {
    name: "omarchy",
    version: "4.6.0rc3-1",
    arch: "x86_64",
    buildDate: 1796225246
  })
  assert.equal(N.parsePackageDesc(rcDesc, "omarchy-dev"), null)

  const edgeDesc = `%NAME%
omarchy-dev

%VERSION%
4.6.0.r8832.gdfe16c2-1

%ARCH%
x86_64
`
  assert.equal(N.parsePackageDesc(edgeDesc, "omarchy-dev").version, "4.6.0.r8832.gdfe16c2-1")
  assert.equal(N.parsePackageDesc(edgeDesc, "omarchy"), null)

  // Markup-shaped or shell-like versions are rejected.
  assert.equal(N.parsePackageDesc("%NAME%\nomarchy\n\n%VERSION%\n<img src=x>\n", "omarchy"), null)
  assert.equal(N.parsePackageDesc("%NAME%\nomarchy\n\n%VERSION%\n4.6.0-1; rm -rf /\n", "omarchy"), null)
  assert.equal(N.parsePackageDesc("%NAME%\nomarchy\n\n%VERSION%\ndev (abc1234)\n", "omarchy"), null)
  assert.equal(N.parsePackageDesc("", "omarchy"), null)
})

test("staying on Stable and watching RC triggers badge, and channel switching stays isolated", () => {
  const t1 = 1796300000000
  const t2 = 1796300060000
  let cache = {}
  const state = { acknowledged: {} }

  // Watching Off never triggers a badge even with cached data.
  cache = N.applyWatchSuccess(cache, "rc", "4.6.0rc3-1", t1)
  cache = N.applyWatchSuccess(cache, "stable", "4.5.0-3", t1)
  cache = N.applyWatchSuccess(cache, "edge", "4.6.0.r8832.gdfe16c2-1", t2)

  assert.equal(N.watchStatus("off", "4.5.0-3", cache, state, false).hasBadge, false)
  assert.equal(N.watchStatus("off", "4.5.0-3", cache, state, false).state, "off")

  // Machine stays on Stable 4.5.0-3 while watching RC (4.6.0rc3-1).
  const rcStatus = plain(N.watchStatus("rc", "4.5.0-3", cache, state, false))
  assert.equal(rcStatus.state, "update-available")
  assert.equal(rcStatus.publishedVersion, "4.6.0rc3-1")
  assert.equal(rcStatus.checkedAt, t1)
  assert.equal(rcStatus.hasBadge, true)
  assert.equal(rcStatus.canAcknowledge, true)

  // Switching to Stable reads Stable's own index (4.5.0-3), not RC's.
  const stableStatus = plain(N.watchStatus("stable", "4.5.0-3", cache, state, false))
  assert.equal(stableStatus.state, "up-to-date")
  assert.equal(stableStatus.publishedVersion, "4.5.0-3")
  assert.equal(stableStatus.hasBadge, false)

  // Switching to Edge reads Edge's own index independently.
  const edgeStatus = plain(N.watchStatus("edge", "4.5.0-3", cache, state, false))
  assert.equal(edgeStatus.state, "update-available")
  assert.equal(edgeStatus.publishedVersion, "4.6.0.r8832.gdfe16c2-1")
  assert.equal(edgeStatus.hasBadge, true)
})

test("acknowledgement persists per channel across restarts and reappears on newer versions", () => {
  const t1 = 1796300000000
  const cache = N.applyWatchSuccess(
    N.applyWatchSuccess({}, "rc", "4.6.0rc3-1", t1),
    "edge",
    "4.6.0.r8832.gdfe16c2-1",
    t1
  )

  let state = N.parseWatchState("")
  assert.equal(N.watchStatus("rc", "4.5.0-3", cache, state, false).hasBadge, true)

  // Mark RC 4.6.0rc3-1 seen and round-trip through watch.json serialization.
  state = N.acknowledgeChannelVersion(state, "rc", "4.6.0rc3-1")
  const persisted = N.parseWatchState(N.serializeWatchState(state))

  // RC is acknowledged after restart, while Edge remains unacknowledged.
  const rcAfterRestart = plain(N.watchStatus("rc", "4.5.0-3", cache, persisted, false))
  assert.equal(rcAfterRestart.state, "acknowledged")
  assert.equal(rcAfterRestart.hasBadge, false)
  assert.equal(rcAfterRestart.canAcknowledge, false)

  const edgeAfterRestart = plain(N.watchStatus("edge", "4.5.0-3", cache, persisted, false))
  assert.equal(edgeAfterRestart.state, "update-available")
  assert.equal(edgeAfterRestart.hasBadge, true)

  // A pkgrel bump on RC (4.6.0rc3-2) shows the badge again.
  const rcPkgrelCache = N.applyWatchSuccess(cache, "rc", "4.6.0rc3-2", t1 + 1000)
  assert.equal(N.watchStatus("rc", "4.5.0-3", rcPkgrelCache, persisted, false).hasBadge, true)

  // A newer RC (4.6.0rc4-1) or final (4.6.0-1) shows the badge again.
  const rcNextCache = N.applyWatchSuccess(cache, "rc", "4.6.0rc4-1", t1 + 2000)
  assert.equal(N.watchStatus("rc", "4.5.0-3", rcNextCache, persisted, false).hasBadge, true)

  const rcFinalCache = N.applyWatchSuccess(cache, "rc", "4.6.0-1", t1 + 3000)
  assert.equal(N.watchStatus("rc", "4.5.0-3", rcFinalCache, persisted, false).hasBadge, true)

  // Malformed or hostile state files are rejected cleanly.
  assert.deepEqual(
    plain(
      N.parseWatchState(
        JSON.stringify({
          acknowledged: {
            rc: "4.6.0rc3-1",
            edge: "<img src=x>",
            off: "4.5.0-3",
            "../evil": "4.5.0-3"
          }
        })
      )
    ),
    { acknowledged: { rc: "4.6.0rc3-1" } }
  )
  assert.deepEqual(plain(N.parseWatchState("not json")), { acknowledged: {} })
})

test("network failures distinguish unavailable from up-to-date and keep last good result", () => {
  const t1 = 1796300000000
  const state = { acknowledged: {} }

  // Failure before any successful check: unavailable, never up-to-date.
  const failedFirst = N.applyWatchFailure({}, "rc", "network")
  const unavailable = plain(N.watchStatus("rc", "4.5.0-3", failedFirst, state, false))
  assert.equal(unavailable.state, "unavailable")
  assert.notEqual(unavailable.state, "up-to-date")
  assert.equal(unavailable.publishedVersion, "")
  assert.equal(unavailable.checkedAt, 0)
  assert.equal(unavailable.error, "network")
  assert.equal(unavailable.hasBadge, false)

  // Transient failure after a successful check keeps the last good version,
  // timestamp, and badge state while surfacing the error.
  let cache = N.applyWatchSuccess({}, "rc", "4.6.0rc3-1", t1)
  cache = N.applyWatchFailure(cache, "rc", "timeout")
  const stale = plain(N.watchStatus("rc", "4.5.0-3", cache, state, false))
  assert.equal(stale.state, "update-available")
  assert.equal(stale.publishedVersion, "4.6.0rc3-1")
  assert.equal(stale.checkedAt, t1)
  assert.equal(stale.error, "timeout")
  assert.equal(stale.hasBadge, true)

  // A subsequent recovery clears the error and updates checkedAt.
  cache = N.applyWatchSuccess(cache, "rc", "4.6.0rc3-1", t1 + 60000)
  const recovered = plain(N.watchStatus("rc", "4.5.0-3", cache, state, false))
  assert.equal(recovered.error, "")
  assert.equal(recovered.checkedAt, t1 + 60000)
  assert.equal(recovered.hasBadge, true)
})

test("badge clears when installed version catches up or watching turns off, and ignores dev checkouts", () => {
  const t1 = 1796300000000
  const cache = N.applyWatchSuccess({}, "rc", "4.6.0rc3-1", t1)
  const state = { acknowledged: {} }

  // Initially newer than Stable 4.5.0-3 -> badge on.
  assert.equal(N.watchStatus("rc", "4.5.0-3", cache, state, false).hasBadge, true)

  // Installed catches up to 4.6.0rc3-1 -> badge clears, up-to-date.
  const caughtUp = plain(N.watchStatus("rc", "4.6.0rc3-1", cache, state, false))
  assert.equal(caughtUp.state, "up-to-date")
  assert.equal(caughtUp.hasBadge, false)

  // Installed moves ahead to 4.6.0-1 -> badge stays cleared, up-to-date.
  const ahead = plain(N.watchStatus("rc", "4.6.0-1", cache, state, false))
  assert.equal(ahead.state, "up-to-date")
  assert.equal(ahead.hasBadge, false)

  // Watching turned off -> badge clears immediately.
  assert.equal(N.watchStatus("off", "4.5.0-3", cache, state, false).hasBadge, false)

  // Dev checkout does not falsely compare against package versions.
  const devStatus = plain(N.watchStatus("rc", "dev (abc1234)", cache, state, false))
  assert.equal(devStatus.state, "unknown-installed")
  assert.equal(devStatus.publishedVersion, "4.6.0rc3-1")
  assert.equal(devStatus.hasBadge, false)
})

test("GitHub release announcements alone never trigger the watched channel badge", () => {
  const githubOnlyFeed = N.parseReleases(
    JSON.stringify([
      {
        tag_name: "v4.6.0",
        name: "v4.6.0",
        prerelease: false,
        draft: false,
        published_at: "2026-12-03T00:00:00Z",
        html_url: "https://github.com/omacom/omarchy/releases/tag/v4.6.0",
        body: "## Highlights\n\n- Big release"
      }
    ])
  )
  assert.equal(githubOnlyFeed[0].tag, "v4.6.0")

  // Package index still only has 4.5.0-3 -> no badge despite GitHub v4.6.0.
  const stableCache = N.applyWatchSuccess({}, "stable", "4.5.0-3", 1796300000000)
  assert.equal(N.watchStatus("stable", "4.5.0-3", stableCache, { acknowledged: {} }, false).hasBadge, false)

  // Package index unavailable -> no badge despite GitHub v4.6.0.
  const failedCache = N.applyWatchFailure({}, "stable", "network")
  assert.equal(N.watchStatus("stable", "4.5.0-3", failedCache, { acknowledged: {} }, false).hasBadge, false)
})

test("all watch translation keys exist in i18n/en.json", () => {
  const requiredKeys = [
    "bar.tooltipUpdate",
    "bar.tooltipCountUpdate",
    "watch.heading",
    "watch.off",
    "watch.stable",
    "watch.rc",
    "watch.edge",
    "watch.refresh",
    "watch.markSeen",
    "watch.checking",
    "watch.version",
    "watch.statusNew",
    "watch.statusSeen",
    "watch.statusUpToDate",
    "watch.statusPublished",
    "watch.statusUnknownInstalled",
    "watch.statusUnavailable",
    "watch.lastChecked",
    "watch.lastCheckedUpdating",
    "watch.lastCheckedError",
    "watch.errorNetwork",
    "watch.errorTimeout",
    "watch.errorOversized",
    "watch.errorUnreadable"
  ]
  for (const key of requiredKeys) {
    assert.ok(strings[key], `missing i18n key: ${key}`)
  }
})

test("bin/newmarchy-channel rejects invalid channel and arch arguments before touching the network", () => {
  for (const args of [[], ["off"], ["invalid"], ["rc", "../etc"], ["rc", "x86_64;id"]]) {
    assert.throws(
      () => execFileSync("bash", [channelScript, ...args], { stdio: "pipe" }),
      (error) => error.status === 2
    )
  }
})
