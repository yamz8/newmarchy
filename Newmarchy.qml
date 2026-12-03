import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Newmarchy.js" as N
import "Features.js" as F

Panel {
  id: root

  moduleName: "yamz8.newmarchy"
  ipcTarget: "yamz8.newmarchy"
  manageIpc: false

  implicitWidth: barButton.implicitWidth
  implicitHeight: barButton.implicitHeight

  // A "new" box (U+F0394, Material Design Icons) from the configured Nerd
  // Font, so it stays monochrome and theme-tinted. No other widget uses it.
  // Circle outline, then eighths of a pie, then a full disc.
  readonly property var progressGlyphs: ["󰝦", "󰪞", "󰪟", "󰪠", "󰪡", "󰪢", "󰪣", "󰪤", "󰪥"]
  readonly property string progressGlyph: {
    const total = root.counts.total;
    const step = total > 0 ? Math.round(8 * root.counts.done / total) : 0;
    // Never full until everything is seen, never empty once something is.
    const shown = root.unseen > 0 ? Math.max(root.counts.done > 0 ? 1 : 0, Math.min(7, step)) : (total > 0 ? 8 : 0);
    return root.progressGlyphs[shown];
  }
  readonly property string notesIcon: "󰏌"
  readonly property string tryIcon: "󰐊"
  readonly property string expandIcon: "󰅀"
  readonly property string collapseIcon: "󰅃"
  readonly property string refreshIcon: "󰑐"

  // Thirty releases of notes are about 300 kB. 4 MiB is headroom that still
  // stops a hostile or hijacked endpoint from growing the shell without bound.
  readonly property int maxResponseBytes: 4 * 1024 * 1024
  // GitHub allows 60 unauthenticated requests an hour; opening the panel
  // only refetches when the last good fetch is older than this.
  readonly property int refetchAfterMs: 10 * 60 * 1000
  // Periodic poll interval for the watched package channel (only active when
  // watchChannel !== "off").
  readonly property int watchPollMs: 30 * 60 * 1000
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/newmarchy"
  readonly property string detectScript: String(Qt.resolvedUrl("bin/newmarchy-detect")).replace(/^file:\/\//, "")
  readonly property string channelScript: String(Qt.resolvedUrl("bin/newmarchy-channel")).replace(/^file:\/\//, "")

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  property string installedVersion: ""
  property var releases: []
  property double fetchedAt: 0
  property bool fetching: false
  property string errorText: ""

  // Watched Omarchy package channel ("off", "stable", "rc", "edge"),
  // independent of the machine's active update channel.
  readonly property string watchChannel: N.normalizeWatchChannel(root.setting("watchChannel", "Off"))
  property var watchState: ({ acknowledged: ({}) })
  property var watchCache: ({})
  property bool watchFetching: false
  property string watchFetchChannel: ""
  property bool watchRefreshQueued: false
  property string _channelStdout: ""
  property bool _channelStdoutDone: false
  property int _channelExitCode: -1
  property bool _channelExited: false
  readonly property var watchInfo: N.watchStatus(root.watchChannel, root.installedVersion, root.watchCache, root.watchState, root.watchFetching)
  readonly property bool hasChannelBadge: root.watchInfo.hasBadge

  // Always the release you are running.
  readonly property string tag: N.defaultTag(root.releases, root.installedVersion)
  property var notes: null
  property var seen: ({})
  property var expanded: ({})
  property var items: []
  property int cursor: 0
  property bool cursorActive: false
  // The checklist split by section, for the section headers; each item keeps
  // its position in the flat list as `index`.
  property var groups: []
  property bool returnPending: false
  property var detectedSignals: []
  // Sections the checklist leaves out (More features, Security, Fixes),
  // shown collapsed and read-only under it, and which of them are open.
  property var more: []
  property var moreOpen: ({})
  // The release's post on omarchy.org, when its GitHub text links to one,
  // and that page's sections once read.
  property string newsUrl: ""
  property string newsFetchedUrl: ""
  property var newsSections: null

  readonly property var counts: N.progress(root.notes, root.seen)
  readonly property int unseen: root.counts.total - root.counts.done

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  onTagChanged: {
    root.expanded = ({});
    root.moreOpen = ({});
    root.rebuildNotes();
  }

  onWatchChannelChanged: {
    if (root.watchChannel === "off") {
      root.watchRefreshQueued = false;
      return;
    }
    root.fetchWatchedChannel(true);
  }

  function watchChannelLabel(channel) {
    var normalized = N.normalizeWatchChannel(channel);
    if (normalized === "stable")
      return strings.t("watch.stable");
    if (normalized === "rc")
      return strings.t("watch.rc");
    if (normalized === "edge")
      return strings.t("watch.edge");
    return strings.t("watch.off");
  }

  function watchErrorText(code) {
    if (code === "timeout")
      return strings.t("watch.errorTimeout");
    if (code === "oversized")
      return strings.t("watch.errorOversized");
    if (code === "unreadable")
      return strings.t("watch.errorUnreadable");
    return strings.t("watch.errorNetwork");
  }

  function formatCheckedAt(ms) {
    if (!ms || ms <= 0)
      return "";
    var date = new Date(ms);
    var now = new Date();
    var locale = Qt.locale(Commons.I18n.formatLocale);
    var sameDay = date.getFullYear() === now.getFullYear() && date.getMonth() === now.getMonth() && date.getDate() === now.getDate();
    return locale.toString(date, sameDay ? locale.timeFormat(Locale.ShortFormat) : locale.dateTimeFormat(Locale.ShortFormat));
  }

  // Persists the watched channel back to this widget's shell.json entry,
  // matching how built-in bar panels store settings.
  function setWatchChannel(channel) {
    var option = N.watchChannelOption(channel);
    if (N.normalizeWatchChannel(option) === root.watchChannel)
      return;
    var entry = {
      id: root.moduleName
    };
    for (var existing in root.settings) {
      if (existing !== "id")
        entry[existing] = root.settings[existing];
    }
    entry.watchChannel = option;
    root.settings = entry;
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry);
  }

  function saveWatchState(next) {
    root.watchState = next;
    watchFile.setText(N.serializeWatchState(next));
  }

  function acknowledgeWatchedChannel() {
    if (!root.watchInfo.canAcknowledge)
      return;
    root.saveWatchState(N.acknowledgeChannelVersion(root.watchState, root.watchChannel, root.watchInfo.publishedVersion));
  }

  function fetchWatchedChannel(force) {
    if (root.watchChannel === "off")
      return;
    var existing = root.watchCache[root.watchChannel];
    if (!force && existing && existing.checkedAt > 0 && Date.now() - existing.checkedAt < root.refetchAfterMs)
      return;
    if (channelProcess.running) {
      if (force || root.watchFetchChannel !== root.watchChannel)
        root.watchRefreshQueued = true;
      return;
    }
    root.watchRefreshQueued = false;
    root.watchFetchChannel = root.watchChannel;
    root.watchFetching = true;
    root._channelStdout = "";
    root._channelStdoutDone = false;
    root._channelExitCode = -1;
    root._channelExited = false;
    channelProcess.command = ["bash", root.channelScript, root.watchChannel];
    channelProcess.running = true;
  }

  function finishChannelFetch() {
    if (!root._channelStdoutDone || !root._channelExited)
      return;
    var channel = root.watchFetchChannel;
    var exitCode = root._channelExitCode;
    var raw = root._channelStdout;
    root.watchFetching = false;

    if (channel !== "" && channel !== "off") {
      if (exitCode === 0) {
        var pkg = N.parsePackageDesc(raw, N.watchPackageName(channel));
        if (pkg && pkg.version !== "")
          root.watchCache = N.applyWatchSuccess(root.watchCache, channel, pkg.version, Date.now());
        else
          root.watchCache = N.applyWatchFailure(root.watchCache, channel, "unreadable");
      } else {
        var code = "network";
        if (exitCode === 28)
          code = "timeout";
        else if (exitCode === 63 || exitCode === 23 || exitCode === 141)
          code = "oversized";
        else if (exitCode === 3)
          code = "unreadable";
        root.watchCache = N.applyWatchFailure(root.watchCache, channel, code);
      }
    }

    if (root.watchRefreshQueued && root.watchChannel !== "off") {
      root.watchRefreshQueued = false;
      Qt.callLater(function () {
        root.fetchWatchedChannel(true);
      });
    }
  }

  function refreshWatch() {
    root.refreshLocal();
    root.fetchWatchedChannel(true);
  }

  // GitHub's notes for the release, or, when its text links to a post on
  // omarchy.org that has been read, that post's. The post is fetched once
  // per URL; until it arrives, or if it can't be read, GitHub's notes stay.
  function rebuildNotes() {
    var base = root.tag !== "" ? N.notesFor(root.releases, root.tag) : null;
    root.newsUrl = root.tag !== "" ? N.newsUrlFor(N.findRelease(root.releases, root.tag)) : "";
    var useNews = root.newsUrl !== "" && root.newsUrl === root.newsFetchedUrl && root.newsSections;
    root.notes = useNews ? N.withNews(base, root.newsSections, root.newsUrl) : base;
    root.refreshItems();
    root.applyDetection();
    if (root.newsUrl !== "" && root.newsUrl !== root.newsFetchedUrl)
      root.fetchNews(root.newsUrl);
  }
  onSeenChanged: refreshItems()

  function refreshItems() {
    var list = N.checklist(root.notes);
    for (var i = 0; i < list.length; i++) {
      var feature = F.featureFor(root.notes.tag, list[i].title);
      list[i].tryLabel = F.canTry(feature, root.detectedSignals) ? feature.tryLabel : "";
      list[i].seen = N.isSeen(root.seen, root.notes.tag, list[i].id);
      list[i].used = list[i].seen && N.wasAutoTicked(root.seen, root.notes.tag, list[i].id);
      list[i].expanded = !!root.expanded[list[i].id];
    }
    var groups = [];
    for (var j = 0; j < list.length; j++) {
      list[j].index = j;
      if (groups.length === 0 || groups[groups.length - 1].title !== list[j].section)
        groups.push({
          title: list[j].section,
          items: []
        });
      groups[groups.length - 1].items.push(list[j]);
    }
    root.items = list;
    root.groups = groups;
    var more = N.moreSections(root.notes);
    for (var m = 0; m < more.length; m++)
      more[m].open = !!root.moreOpen[more[m].title];
    root.more = more;
    root.cursor = Math.max(0, Math.min(root.cursor, list.length - 1));
  }

  function saveSeen(next) {
    root.seen = next;
    seenFile.setText(N.serializeSeen(next));
  }

  function setChecked(ids, value) {
    if (root.notes && ids.length > 0)
      root.saveSeen(N.setSeen(root.seen, root.notes.tag, ids, value));
  }

  function toggleSeen(item) {
    if (item)
      root.setChecked([item.id], !item.seen);
  }

  function toggleAll() {
    root.setChecked(root.items.map(function (item) {
      return item.id;
    }), root.unseen > 0);
  }

  function toggleMore(title) {
    var next = {};
    for (var key in root.moreOpen)
      next[key] = root.moreOpen[key];
    next[title] = !next[title];
    root.moreOpen = next;
    root.refreshItems();
  }

  // A detail block as escaped StyledText, its code spans in the foreground.
  function styled(text) {
    return N.styledText(text, String(root.foreground));
  }

  function toggleExpanded(item) {
    if (!item)
      return;
    var next = {};
    for (var key in root.expanded)
      next[key] = root.expanded[key];
    next[item.id] = !item.expanded;
    root.expanded = next;
    root.refreshItems();
  }

  // The first arrow key only shows the cursor, as in the built-in panels.
  function moveCursor(delta) {
    if (root.items.length === 0)
      return;
    if (!root.cursorActive) {
      root.cursorActive = true;
      return;
    }
    root.cursor = Math.max(0, Math.min(root.items.length - 1, root.cursor + delta));
    root.scrollCursorIntoView();
  }

  function cursorItem() {
    return root.cursorActive ? root.items[root.cursor] : null;
  }

  function scrollCursorIntoView() {
    Qt.callLater(function () {
      var row = rowFor(root.cursor);
      if (!row || !panelFlick)
        return;
      var margin = Style.space(6);
      var top = row.mapToItem(panelFlick.contentItem, 0, 0).y;
      var bottom = top + row.height;
      var maxY = Math.max(0, panelFlick.contentHeight - panelFlick.height);
      if (top < panelFlick.contentY + margin)
        panelFlick.contentY = Math.max(0, top - margin);
      else if (bottom > panelFlick.contentY + panelFlick.height - margin)
        panelFlick.contentY = Math.min(maxY, bottom + margin - panelFlick.height);
    });
  }

  function rowFor(index) {
    for (var g = 0; g < groupRepeater.count; g++) {
      var group = groupRepeater.itemAt(g);
      for (var r = 0; group && r < group.rows.count; r++) {
        var row = group.rows.itemAt(r);
        if (row && row.item.index === index)
          return row;
      }
    }
    return null;
  }

  // Opens the feature and ticks the item. The panel closes first so a menu
  // or panel the command opens is not hidden behind it.
  // The panel header's progress ring: a faint
  // track and an arc that fills clockwise from twelve o'clock.
  function paintRing(ctx, cx, cy, outer, fraction, track, fill) {
    const line = Math.max(2, Math.round(outer * 2 / 9));
    const r = outer - line / 2;
    ctx.lineWidth = line;
    ctx.lineCap = "round";
    ctx.strokeStyle = track;
    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, 2 * Math.PI);
    ctx.stroke();
    if (fraction > 0) {
      ctx.strokeStyle = fill;
      ctx.beginPath();
      ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.min(1, fraction));
      ctx.stroke();
    }
  }

  function tryItem(item) {
    var feature = item && root.notes ? F.featureFor(root.notes.tag, item.title) : null;
    if (!F.canTry(feature, root.detectedSignals))
      return;
    root.setChecked([item.id], true);
    root.close();
    Quickshell.execDetached(F.tryArgv(feature, function (key) {
      return strings.t(key);
    }));
  }

  // Ticks what bin/newmarchy-detect has seen you use, at most once per item
  // (see N.applyDetected), so an untick sticks.
  function applyDetection() {
    if (!root.notes || root.detectedSignals.length === 0)
      return;
    var result = N.applyDetected(root.seen, root.notes.tag, F.detectedIds(root.notes, root.detectedSignals));
    if (result.ticked.length > 0)
      root.saveSeen(result.seen);
  }

  function refreshLocal() {
    if (!versionProcess.running)
      versionProcess.running = true;
    if (!detectProcess.running)
      detectProcess.running = true;
  }

  function openNotes() {
    Quickshell.execDetached(["omarchy-launch-browser", root.notes ? root.notes.sourceUrl : N.RELEASES_PAGE]);
    root.close();
  }

  // curl is capped twice over: --max-filesize stops a transfer at the limit
  // even without a Content-Length, and head -c holds the same bound on curl
  // builds that only honour a declared one. pipefail keeps curl's status.
  // The URL is a positional argument after --, never spliced into the script.
  function fetchReleases(force) {
    if (root.fetching || (!force && root.fetchedAt > 0 && Date.now() - root.fetchedAt < root.refetchAfterMs))
      return;
    root.fetching = true;
    root.errorText = "";
    fetchProcess.command = ["bash", "-c", "set -o pipefail; curl -fsSL --max-time 15 --connect-timeout 5 " + "--max-filesize " + root.maxResponseBytes + " -H 'Accept: application/vnd.github+json' " + "--user-agent newmarchy/1.0 -- \"$1\" | head -c " + root.maxResponseBytes, "newmarchy", N.RELEASES_URL];
    fetchProcess.running = true;
  }

  function applyReleases(raw) {
    root.fetching = false;
    if (raw.length >= root.maxResponseBytes) {
      root.errorText = strings.t("error.oversized");
      return;
    }
    try {
      root.releases = N.parseReleases(raw);
    } catch (error) {
      root.errorText = raw === "" || String(error.message).indexOf("JSON") >= 0 ? strings.t("error.unreadable") : strings.t("error.api").arg(String(error.message));
      return;
    }
    root.fetchedAt = Date.now();
    // A re-fetch can bring new notes for the same tag.
    root.rebuildNotes();
  }

  // The same caps as the GitHub fetch. The URL has already matched
  // N.NEWS_URL, and goes in as a positional argument.
  function fetchNews(url) {
    if (newsProcess.running)
      return;
    root.newsFetchedUrl = url;
    root.newsSections = null;
    newsProcess.command = ["bash", "-c", "set -o pipefail; curl -fsSL --proto =https --max-time 15 --connect-timeout 5 " + "--max-filesize " + root.maxResponseBytes + " --user-agent newmarchy/1.0 -- \"$1\" | head -c " + root.maxResponseBytes, "newmarchy", url];
    newsProcess.running = true;
  }

  function applyNews(raw) {
    if (raw.length >= root.maxResponseBytes)
      return;
    var sections = N.parseNewsPage(raw);
    if (N.countItems(sections) === 0)
      return;
    root.newsSections = sections;
    root.rebuildNotes();
  }

  function networkError(exitCode) {
    // 28 is curl's timeout; 63, 23 and 141 all mean the response outgrew the cap.
    if (exitCode === 28)
      return strings.t("error.timeout");
    if (exitCode === 63 || exitCode === 23 || exitCode === 141)
      return strings.t("error.oversized");
    return strings.t("error.network");
  }

  onOpenedChanged: {
    if (!root.opened)
      return;
    root.cursorActive = false;
    root.cursor = 0;
    if (panelFlick)
      panelFlick.contentY = 0;
    root.refreshLocal();
    root.fetchReleases(false);
    root.fetchWatchedChannel(false);
    Qt.callLater(function () {
      keys.forceActiveFocus();
    });
  }

  Component.onCompleted: {
    Quickshell.execDetached(["mkdir", "-p", root.stateDir]);
    root.refreshLocal();
    root.fetchReleases(true);
    if (root.watchChannel !== "off")
      root.fetchWatchedChannel(true);
  }

  IpcHandler {
    target: root.ipcTarget

    function open(): void {
      root.open();
    }
    function close(): void {
      root.close();
    }
    function show(): void {
      root.open();
    }
    function hide(): void {
      root.close();
    }
    function toggle(): void {
      root.toggle();
    }
    // omarchy-shell yamz8.newmarchy unseen  -> "17"
    function unseen(): string {
      return String(root.unseen);
    }
    // omarchy-shell yamz8.newmarchy refresh
    function refresh(): string {
      root.refreshLocal();
      root.fetchReleases(true);
      if (root.watchChannel !== "off")
        root.fetchWatchedChannel(true);
      return "ok";
    }
  }

  // The installed version and the detector are local and cheap. Re-reading
  // them hourly moves the badge to a new release after an update without a
  // shell restart.
  Timer {
    interval: 60 * 60 * 1000
    running: true
    repeat: true
    onTriggered: root.refreshLocal()
  }

  // Runs only while a release channel is actively being watched.
  Timer {
    interval: root.watchPollMs
    running: root.watchChannel !== "off"
    repeat: true
    onTriggered: root.fetchWatchedChannel(true)
  }

  Process {
    id: versionProcess

    command: ["omarchy-version"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var version = String(text || "").trim();
        if (version !== "")
          root.installedVersion = version;
      }
    }
  }

  // Local and read-only; see bin/newmarchy-detect. Its output is a handful
  // of words, matched against a fixed list.
  Process {
    id: detectProcess

    command: ["bash", root.detectScript]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.detectedSignals = F.parseSignals(String(text || "").slice(0, 4096));
        root.refreshItems();
        root.applyDetection();
      }
    }
  }

  Process {
    id: fetchProcess

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.fetching && root.errorText === "")
          root.applyReleases(text);
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
    }
    onExited: function (exitCode) {
      if (exitCode !== 0) {
        root.fetching = false;
        root.errorText = root.networkError(exitCode);
      }
    }
  }

  // A failed read leaves GitHub's notes in place until the shell restarts.
  Process {
    id: newsProcess

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyNews(String(text || ""))
    }
    stderr: StdioCollector {
      waitForEnd: true
    }
  }

  // Read-only fetch of the watched channel's official pacman index; see
  // bin/newmarchy-channel.
  Process {
    id: channelProcess

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root._channelStdout = String(text || "");
        root._channelStdoutDone = true;
        root.finishChannelFetch();
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
    }
    onExited: function (exitCode) {
      root._channelExitCode = exitCode;
      root._channelExited = true;
      root.finishChannelFetch();
    }
  }

  FileView {
    id: seenFile

    path: root.stateDir + "/seen.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.seen = N.parseSeen(text())
    onLoadFailed: root.seen = ({})
    onFileChanged: reload()
  }

  FileView {
    id: watchFile

    path: root.stateDir + "/watch.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.watchState = N.parseWatchState(text())
    onLoadFailed: root.watchState = ({ acknowledged: ({}) })
    onFileChanged: reload()
  }

  BarIconButton {
    id: barButton

    anchors.fill: parent
    bar: root.bar
    // A font glyph like every other bar icon, so it takes the bar's own size
    // and centring: a circle that fills in eighths as you check items off.
    text: root.progressGlyph
    tooltipText: {
      if (root.hasChannelBadge) {
        var channelName = root.watchChannelLabel(root.watchInfo.channel);
        var ver = root.watchInfo.publishedVersion;
        if (root.unseen > 0)
          return strings.tn("bar.tooltipCountUpdate", root.unseen).arg(Commons.I18n.formatNumber(root.unseen)).arg(channelName).arg(ver);
        return strings.t("bar.tooltipUpdate").arg(channelName).arg(ver);
      }
      return root.unseen > 0 ? strings.tn("bar.tooltipCount", root.unseen).arg(Commons.I18n.formatNumber(root.unseen)) : strings.t("bar.tooltip");
    }

    onPressed: function (mouseButton) {
      if (mouseButton === Qt.RightButton)
        root.openNotes();
      else
        root.toggle();
    }

    // Channel update badge: a small attention dot at the upper-right corner of
    // the progress glyph with a bar-background halo cutout, distinct from the
    // monochrome checklist progress ring.
    Rectangle {
      id: channelBadgeHalo

      readonly property real dotSize: Math.max(4, Math.round(Style.space(5)))
      readonly property real haloPad: Math.max(1, Math.round(Style.space(1)))
      readonly property real offset: barButton.visualIconSize * 0.46

      visible: root.hasChannelBadge
      width: dotSize + haloPad * 2
      height: width
      radius: width / 2
      color: root.bar && root.bar.transparent ? "transparent" : Commons.Color.bar.background
      x: LayoutMirroring.enabled ? Math.round(barButton.width / 2 - offset - width / 2) : Math.round(barButton.width / 2 + offset - width / 2)
      y: Math.round(barButton.height / 2 - offset - height / 2)
      z: 2

      Rectangle {
        anchors.centerIn: parent
        width: channelBadgeHalo.dotSize
        height: width
        radius: width / 2
        color: Commons.Color.accent
      }
    }
  }

  KeyboardPanel {
    id: popout

    anchorItem: barButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keys
    contentWidth: popout.fittedContentWidth(Style.space(380))
    contentHeight: popout.fittedContentHeight(column.implicitHeight, Style.space(560))

    PanelKeyCatcher {
      id: keys

      anchors.fill: parent
      focus: true
      onCloseRequested: root.close()
      onTabRequested: function (direction) {
        root.switchPanel(direction);
      }
      onMoveRequested: function (dx, dy) {
        if (dy !== 0)
          root.moveCursor(dy);
      }
      onReturnRequested: {
        root.returnPending = true;
        root.toggleExpanded(root.cursorItem());
      }
      onActivateRequested: {
        if (root.returnPending)
          root.returnPending = false;
        else
          root.toggleSeen(root.cursorItem());
      }
      onTextKey: function (text) {
        if (text === "t")
          root.tryItem(root.cursorItem());
        else if (text === "a")
          root.toggleAll();
      }

      Flickable {
        id: panelFlick

        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar {
          policy: ScrollBar.AsNeeded
        }

        Column {
          id: column

          width: panelFlick.width
          spacing: Style.space(12)

          PanelHero {
            width: parent.width
            title: root.notes ? strings.t("hero.title").arg(String(root.notes.tag).replace(/^v/, "")) : strings.t("hero.titleLoading")
            meta: !root.notes ? strings.t("hero.metaLoading") : root.unseen === 0 && root.counts.total > 0 ? strings.t("hero.allSeen") : strings.t("hero.meta").arg(Commons.I18n.formatNumber(root.counts.done)).arg(Commons.I18n.formatNumber(root.counts.total))
            foreground: root.foreground
            fontFamily: root.fontFamily

            // A progress ring: how much of this release you've seen.
            iconComponent: Component {
              Canvas {
                id: ring

                readonly property var owner: popout.owner
                readonly property real fraction: owner.counts.total > 0 ? owner.counts.done / owner.counts.total : 0
                readonly property color track: Qt.rgba(owner.foreground.r, owner.foreground.g, owner.foreground.b, 0.18)
                readonly property color fill: Commons.Color.accent

                implicitWidth: Style.font.displayLarge
                implicitHeight: implicitWidth
                onFractionChanged: requestPaint()
                onFillChanged: requestPaint()
                onTrackChanged: requestPaint()

                onPaint: {
                  const ctx = getContext("2d")
                  ctx.reset()
                  owner.paintRing(ctx, width / 2, height / 2, Math.min(width, height) / 2, fraction, track, fill)
                }

                Text {
                  anchors.centerIn: parent
                  visible: ring.fraction >= 1
                  text: "✓"
                  textFormat: Text.PlainText
                  color: ring.fill
                  font.family: ring.owner.fontFamily
                  font.pixelSize: Style.font.title
                  font.bold: true
                }
              }
            }

            // PanelHero resolves `root` to itself inside this component, so
            // the panel's state is reached through `popout.owner`.
            // One accent-tinted square, like the Agents panel's hero buttons.
            // Mark all / clear stays on the `a` key.
            trailingControl: Component {
              Rectangle {
                id: notesButton

                readonly property var owner: popout.owner
                readonly property color accent: Commons.Color.accent

                implicitWidth: Style.space(34)
                implicitHeight: implicitWidth
                radius: Style.cornerRadius
                color: Qt.rgba(accent.r, accent.g, accent.b, notesMouse.containsMouse ? 0.3 : 0.12)
                border.width: notesMouse.containsMouse ? Math.max(1, Style.hoverBorderWidth) : 0
                border.color: accent

                Text {
                  anchors.centerIn: parent
                  text: notesButton.owner.notesIcon
                  textFormat: Text.PlainText
                  color: notesButton.accent
                  font.family: notesButton.owner.fontFamily
                  font.pixelSize: Style.font.heading
                }

                MouseArea {
                  id: notesMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: notesButton.owner.openNotes()
                }

                PanelToolTip {
                  visible: notesMouse.containsMouse
                  text: notesButton.owner.notes && notesButton.owner.notes.sourceLabel !== notesButton.owner.notes.tag ? strings.t("hero.notesFrom").arg(notesButton.owner.notes.sourceLabel) : strings.t("hero.notes")
                }
              }
            }
          }

          Column {
            id: watchSection

            width: parent.width
            spacing: Style.space(8)

            PanelSeparator {
              width: parent.width
              foreground: root.foreground
            }

            Item {
              width: parent.width
              implicitHeight: Math.max(watchHeader.implicitHeight, watchRefreshButton.visible ? watchRefreshButton.implicitHeight : 0)

              PanelSectionHeader {
                id: watchHeader

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: strings.t("watch.heading").toUpperCase()
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              PanelActionButton {
                id: watchRefreshButton

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: root.watchInfo.watching
                enabled: !root.watchFetching
                iconText: root.refreshIcon
                tooltipText: strings.t("watch.refresh")
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.refreshWatch()
              }
            }

            ButtonGroup {
              id: watchSelector

              focusable: false
              value: root.watchChannel
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              spacing: Style.space(6)
              options: [
                {
                  value: "off",
                  label: strings.t("watch.off")
                },
                {
                  value: "stable",
                  label: strings.t("watch.stable")
                },
                {
                  value: "rc",
                  label: strings.t("watch.rc")
                },
                {
                  value: "edge",
                  label: strings.t("watch.edge")
                }
              ]
              onChanged: function (value) {
                root.setWatchChannel(value);
              }
            }

            BorderSurface {
              id: watchCard

              visible: root.watchInfo.watching
              width: parent.width
              implicitHeight: watchCardRow.implicitHeight + Style.space(16)
              radius: Style.cornerRadius
              color: root.watchInfo.hasBadge ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.08) : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.03)
              borderSpec: root.watchInfo.hasBadge ? Border.controlSpec("selected", root.foreground, root.accent) : Border.controlSpec("normal", root.foreground, root.accent)

              RowLayout {
                id: watchCardRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(8)

                ColumnLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(2)

                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: {
                      var channelName = root.watchChannelLabel(root.watchInfo.channel);
                      if (root.watchInfo.publishedVersion !== "")
                        return strings.t("watch.version").arg(channelName).arg(root.watchInfo.publishedVersion);
                      if (root.watchInfo.state === "unavailable")
                        return strings.t("watch.statusUnavailable").arg(channelName);
                      return strings.t("watch.checking").arg(channelName);
                    }
                    color: root.watchInfo.state === "unavailable" ? Commons.Color.warning : root.watchInfo.publishedVersion !== "" ? root.foreground : root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: root.watchInfo.hasBadge
                    elide: Text.ElideRight
                  }

                  Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    textFormat: Text.PlainText
                    text: {
                      if (root.watchInfo.state === "update-available")
                        return strings.t("watch.statusNew").arg(root.installedVersion);
                      if (root.watchInfo.state === "acknowledged")
                        return strings.t("watch.statusSeen").arg(root.installedVersion);
                      if (root.watchInfo.state === "up-to-date")
                        return strings.t("watch.statusUpToDate");
                      if (root.watchInfo.state === "unknown-installed") {
                        var channelName = root.watchChannelLabel(root.watchInfo.channel);
                        return root.installedVersion !== "" ? strings.t("watch.statusUnknownInstalled").arg(channelName).arg(root.installedVersion) : strings.t("watch.statusPublished").arg(channelName);
                      }
                      if (root.watchInfo.state === "unavailable")
                        return root.watchErrorText(root.watchInfo.error);
                      return "";
                    }
                    color: root.watchInfo.hasBadge ? root.accent : root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    wrapMode: Text.WordWrap
                  }

                  Text {
                    Layout.fillWidth: true
                    visible: root.watchInfo.checkedAt > 0
                    textFormat: Text.PlainText
                    text: {
                      if (root.watchInfo.checkedAt <= 0)
                        return "";
                      var formatted = root.formatCheckedAt(root.watchInfo.checkedAt);
                      if (root.watchInfo.fetching)
                        return strings.t("watch.lastCheckedUpdating").arg(formatted);
                      if (root.watchInfo.error !== "")
                        return strings.t("watch.lastCheckedError").arg(formatted);
                      return strings.t("watch.lastChecked").arg(formatted);
                    }
                    color: root.watchInfo.error !== "" ? Commons.Color.warning : root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }

                Button {
                  Layout.alignment: Qt.AlignVCenter
                  visible: root.watchInfo.canAcknowledge
                  text: strings.t("watch.markSeen")
                  bordered: true
                  focusable: false
                  foreground: root.foreground
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.caption
                  horizontalPadding: Style.space(8)
                  verticalPadding: Style.space(4)
                  onClicked: root.acknowledgeWatchedChannel()
                }
              }
            }
          }

          Text {
            width: parent.width
            visible: root.items.length === 0
            text: root.errorText !== "" ? root.errorText : root.fetching || !root.notes ? strings.t("empty.loading") : strings.t("empty.noNotes")
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          Repeater {
            id: groupRepeater

            model: root.groups

            Column {
              id: group

              required property var modelData
              property alias rows: rowRepeater

              width: column.width
              spacing: Style.space(10)

              PanelSeparator {
                width: parent.width
                foreground: root.foreground
              }

              PanelSectionHeader {
                visible: String(group.modelData.title) !== ""
                text: String(group.modelData.title).toUpperCase()
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Column {
                width: parent.width
                spacing: Style.space(4)

                Repeater {
                  id: rowRepeater

                  model: group.modelData.items

                  ItemRow {
                    required property var modelData

                    width: group.width
                    item: modelData
                  }
                }
              }
            }
          }

          // The rest of the release, in the order the notes give it,
          // collapsed. Read-only: nothing here counts toward the badge.
          Repeater {
            model: root.more

            Column {
              id: moreGroup

              required property var modelData

              width: column.width
              spacing: Style.space(8)

              PanelSeparator {
                width: parent.width
                foreground: root.foreground
              }

              Item {
                width: parent.width
                implicitHeight: moreHeader.implicitHeight

                PanelSectionHeader {
                  id: moreHeader

                  anchors.left: parent.left
                  anchors.right: moreChevron.left
                  text: String(moreGroup.modelData.title).toUpperCase() + " · " + Commons.I18n.formatNumber(moreGroup.modelData.items.length)
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                }

                Text {
                  id: moreChevron

                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  text: moreGroup.modelData.open ? root.collapseIcon : root.expandIcon
                  textFormat: Text.PlainText
                  color: moreMouse.containsMouse ? root.foreground : root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                MouseArea {
                  id: moreMouse

                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.toggleMore(moreGroup.modelData.title)
                }
              }

              Column {
                visible: moreGroup.modelData.open
                width: parent.width
                spacing: Style.space(4)

                Repeater {
                  model: moreGroup.modelData.open ? moreGroup.modelData.items : []

                  // A hanging indent, so a wrapped line lines up with the
                  // text and not with the dot.
                  Row {
                    required property var modelData

                    x: Style.space(10)
                    width: moreGroup.width - Style.space(20)
                    spacing: Style.space(6)

                    Text {
                      id: moreDot

                      text: "·"
                      textFormat: Text.PlainText
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                    }

                    Text {
                      width: parent.width - moreDot.width - parent.spacing
                      text: parent.modelData.title
                      textFormat: Text.PlainText
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      wrapMode: Text.WordWrap
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // One checklist item, built like the rows of the built-in panels: shared
  // cursor chrome, a checkbox like MultiSelect's, a title over a dim caption,
  // and an icon action on the trailing edge.
  component ItemRow: CursorSurface {
    id: itemRow

    property var item: ({})
    readonly property bool canTry: String(item.tryLabel || "") !== ""

    hasCursor: root.cursorActive && root.cursor === item.index
    foreground: root.foreground
    implicitHeight: rowContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: {
        root.cursorActive = true;
        root.cursor = itemRow.item.index;
      }
      onClicked: root.toggleExpanded(itemRow.item)
    }

    RowLayout {
      id: rowContent

      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      BorderSurface {
        id: checkbox

        Layout.alignment: Qt.AlignTop
        Layout.topMargin: Style.space(2)
        width: Style.space(16)
        height: Style.space(16)
        radius: Math.max(2, Style.cornerRadius / 2)
        color: itemRow.item.seen ? Style.selectedFillFor(root.foreground, root.accent) : "transparent"
        borderSpec: itemRow.item.seen ? Border.controlSpec("selected", root.foreground, root.accent) : Border.controlSpec("normal", root.foreground, root.accent)

        Text {
          anchors.centerIn: parent
          visible: !!itemRow.item.seen
          text: "✓"
          textFormat: Text.PlainText
          color: Style.selectedStateColor(root.foreground, root.accent)
          font.family: root.fontFamily
          font.pixelSize: Math.round(checkbox.height * 0.85)
          font.bold: true
        }

        MouseArea {
          anchors.fill: parent
          anchors.margins: -Style.space(6)
          cursorShape: Qt.PointingHandCursor
          onClicked: root.toggleSeen(itemRow.item)
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.space(1)

        Text {
          Layout.fillWidth: true
          text: String(itemRow.item.title || "")
          textFormat: Text.PlainText
          color: itemRow.item.seen ? root.dim : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
          maximumLineCount: itemRow.item.expanded ? 6 : 2
          elide: Text.ElideRight
        }

        // Collapsed: the first line of the detail, or why it was ticked.
        Text {
          Layout.fillWidth: true
          visible: !itemRow.item.expanded && text !== ""
          text: itemRow.item.used ? strings.t("item.used") : String(itemRow.item.detail || "").split("\n")[0].replace(/^\s*•\s*/, "")
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
        }

        // Expanded: the whole detail, in its paragraphs, lists and code.
        DetailBlocks {
          Layout.fillWidth: true
          Layout.topMargin: Style.space(2)
          visible: !!itemRow.item.expanded
          blocks: !itemRow.item.expanded ? [] : itemRow.item.blocks && itemRow.item.blocks.length > 0 ? itemRow.item.blocks : itemRow.item.detail ? [{ kind: "p", text: String(itemRow.item.detail), plain: String(itemRow.item.detail) }] : []
        }
      }

      PanelActionButton {
        Layout.alignment: Qt.AlignTop
        visible: itemRow.canTry
        iconText: root.tryIcon
        tooltipText: itemRow.item.tryLabel ? strings.t(itemRow.item.tryLabel) : ""
        foreground: root.foreground
        fontFamily: root.fontFamily
        hasCursor: itemRow.hasCursor
        onClicked: root.tryItem(itemRow.item)
      }
    }
  }
  // An item's full text in the shape the notes gave it (N.finishBlocks):
  // paragraphs with room between them, bullets on a hanging indent, the line
  // that introduces a list as a small uppercase label over it, and code
  // blocks set in from a rule. Keys, commands and paths are in the
  // foreground against the dim prose, so they can be picked out at a glance.
  // Prose is StyledText, but only as N.styledText returns it: everything from
  // the notes escaped, and the one tag in it the color added for code.
  component DetailBlocks: Column {
    id: detail

    property var blocks: []

    Repeater {
      model: detail.blocks

      Item {
        id: block

        required property var modelData
        required property int index

        readonly property string kind: String(modelData.kind || "p")
        readonly property string before: index > 0 ? String(detail.blocks[index - 1].kind || "") : ""
        readonly property real marker: Style.space(12)
        readonly property real indent: kind === "li" ? marker * (modelData.depth ? 2 : 1) : kind === "pre" ? Style.space(8) : 0
        // Bullets of one list sit close; a label opens a new group.
        readonly property real gap: index === 0 ? 0 : kind === "lead" ? Style.space(10) : kind === "li" && (before === "li" || before === "lead") ? Style.space(3) : Style.space(6)

        width: detail.width
        implicitHeight: gap + (kind === "lead" ? label.implicitHeight : kind === "pre" ? code.implicitHeight : prose.implicitHeight)

        Text {
          id: label
          visible: block.kind === "lead"
          y: block.gap
          width: parent.width
          text: visible ? String(block.modelData.plain || "").replace(/:\s*$/, "").toUpperCase() : ""
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 1
          wrapMode: Text.WordWrap
        }

        Text {
          visible: block.kind === "li"
          x: block.indent - block.marker
          anchors.baseline: prose.baseline
          text: "•"
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        Rectangle {
          visible: block.kind === "pre"
          y: block.gap
          width: Math.max(1, Style.spacing.hairline)
          height: code.implicitHeight
          color: root.dim
        }

        Text {
          id: code
          visible: block.kind === "pre"
          x: block.indent
          y: block.gap
          width: parent.width - x
          text: visible ? String(block.modelData.plain || "") : ""
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WrapAnywhere
          lineHeight: 1.15
        }

        Text {
          id: prose
          visible: block.kind === "p" || block.kind === "li"
          x: block.indent
          y: block.gap
          width: parent.width - x
          text: visible ? root.styled(block.modelData.text) : ""
          textFormat: Text.StyledText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
          lineHeight: 1.15
          Accessible.name: String(block.modelData.plain || "")
        }
      }
    }
  }
}
