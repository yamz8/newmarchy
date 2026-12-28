import QtQuick
import QtQuick.Controls
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Networking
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

  // Off the bar once every item is seen; it returns with the next release's
  // notes. Kept while the panel is open, so ticking the last item doesn't
  // pull the panel's anchor out from under it.
  visible: root.opened || !(root.counts.total > 0 && root.unseen === 0)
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

  // Thirty releases of notes are about 300 kB. 4 MiB is headroom that still
  // stops a hostile or hijacked endpoint from growing the shell without bound.
  readonly property int maxResponseBytes: 4 * 1024 * 1024
  // GitHub allows 60 unauthenticated requests an hour; opening the panel
  // only refetches when the last good fetch is older than this.
  readonly property int refetchAfterMs: 10 * 60 * 1000
  readonly property int firstRetryMs: 60 * 1000
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/newmarchy"
  readonly property string detectScript: String(Qt.resolvedUrl("bin/newmarchy-detect")).replace(/^file:\/\//, "")

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.55)
  // Body text to read, not skim past: the lists under the collapsed
  // sections and an expanded item's detail. Brighter than dim, and still a
  // step below the foreground, so code, keys and paths in it stand out.
  readonly property color soft: Qt.darker(foreground, 1.25)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  property string installedVersion: ""
  property var releases: []
  property double fetchedAt: 0
  property bool fetching: false
  property string errorText: ""

  // Always the release you are running.
  readonly property string tag: N.defaultTag(root.releases, root.installedVersion)
  property var notes: null
  property var seen: ({})
  property var expanded: ({})
  property var items: []
  // Nothing is written to the state file before it has been read, so a
  // tick made by detection at startup can't overwrite the ones you made.
  property bool seenReady: false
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
    if (!root.seenReady)
      return;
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

  function markSeenReady() {
    if (root.seenReady)
      return;
    root.seenReady = true;
    root.applyDetection();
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
    root.scrollRowIntoView(item.index);
  }

  // The first arrow key only shows the cursor, as in the built-in panels.
  function moveCursor(delta) {
    if (root.items.length === 0)
      return;
    if (!root.cursorActive) {
      root.cursorActive = true;
      return;
    }
    // A row taller than what is showing is read through before moving on.
    if (root.scrollWithinRow(delta))
      return;
    // Down on the last item scrolls on to the end, so the collapsed
    // sections below the checklist can be read without a mouse.
    if (delta > 0 && root.cursor === root.items.length - 1) {
      panelFlick.contentY = Math.max(0, panelFlick.contentHeight - panelFlick.height);
      return;
    }
    root.cursor = Math.max(0, Math.min(root.items.length - 1, root.cursor + delta));
    root.scrollRowIntoView(root.cursor);
  }

  // Scrolls a step through the cursor's row when it runs past the edge of
  // the panel in that direction. False when there is nothing more of it.
  function scrollWithinRow(delta) {
    var row = rowFor(root.cursor);
    if (!row)
      return false;
    var margin = Style.space(6);
    var top = row.mapToItem(panelFlick.contentItem, 0, 0).y - margin;
    var bottom = top + row.height + 2 * margin;
    var viewTop = panelFlick.contentY;
    var viewBottom = viewTop + panelFlick.height;
    var hidden = delta > 0 ? bottom - viewBottom : viewTop - top;
    // Scrolled out of sight with the mouse: move the cursor as usual.
    if (hidden < 1 || bottom <= viewTop || top >= viewBottom)
      return false;
    var target = viewTop + (delta > 0 ? 1 : -1) * Math.min(hidden, Style.space(80));
    target = Math.max(0, Math.min(panelFlick.contentHeight - panelFlick.height, target));
    if (Math.abs(target - viewTop) < 1)
      return false;
    panelFlick.contentY = target;
    return true;
  }

  function cursorItem() {
    return root.cursorActive ? root.items[root.cursor] : null;
  }

  // A row taller than the panel is lined up by its top, to be read from there.
  function scrollRowIntoView(index) {
    Qt.callLater(function () {
      var row = rowFor(index);
      if (!row || !panelFlick)
        return;
      var margin = Style.space(6);
      var top = row.mapToItem(panelFlick.contentItem, 0, 0).y;
      var bottom = top + row.height;
      var maxY = Math.max(0, panelFlick.contentHeight - panelFlick.height);
      if (top < panelFlick.contentY + margin)
        panelFlick.contentY = Math.max(0, top - margin);
      else if (bottom > panelFlick.contentY + panelFlick.height - margin)
        panelFlick.contentY = Math.min(maxY, top - margin, bottom + margin - panelFlick.height);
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
    if (!root.seenReady || !root.notes || root.detectedSignals.length === 0)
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
    const maxAge = root.awaitingRelease() ? root.firstRetryMs : root.refetchAfterMs;
    if (root.fetching || fetchProcess.running || (!force && root.fetchedAt > 0 && Date.now() - root.fetchedAt < maxAge))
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
    if (root.awaitingRelease())
      root.scheduleRetry();
    else
      root.retryDelayMs = root.firstRetryMs;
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
    Qt.callLater(function () {
      keys.forceActiveFocus();
    });
  }

  Component.onCompleted: {
    Quickshell.execDetached(["mkdir", "-p", root.stateDir]);
    root.refreshLocal();
    root.fetchReleases(true);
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
      root.fetchReleases(true);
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
    onTriggered: {
      root.refreshLocal();
      root.fetchReleases(false);
    }
  }

  // The fetch at login often runs before the network is up. Without a retry
  // the bar showed an empty circle until the panel was opened. The delay
  // doubles up to 30 minutes, so a rate limit isn't spent on retries.
  property int retryDelayMs: root.firstRetryMs

  function scheduleRetry() {
    if (retryTimer.running)
      return;
    retryTimer.interval = root.retryDelayMs;
    retryTimer.start();
    root.retryDelayMs = Math.min(root.retryDelayMs * 2, 30 * 60 * 1000);
  }

  // The release you are running isn't in the list yet; see N.awaitingRelease.
  function awaitingRelease() {
    return N.awaitingRelease(root.releases, root.installedVersion);
  }

  // After an update, look for the new release right away, then on the retry
  // timer until GitHub lists it.
  onInstalledVersionChanged: {
    if (!root.awaitingRelease())
      return;
    retryTimer.stop();
    root.retryDelayMs = root.firstRetryMs;
    root.scheduleRetry();
    root.fetchReleases(true);
  }

  // Fetch again whatever failed or is missing: the release notes, or the
  // omarchy.org post.
  function retryFailed() {
    if (root.fetchedAt === 0 || root.errorText !== "" || root.awaitingRelease())
      root.fetchReleases(true);
    else if (root.newsUrl !== "" && root.newsFetchedUrl === "")
      root.rebuildNotes();
  }

  Timer {
    id: retryTimer

    onTriggered: root.retryFailed()
  }

  // Fetch the moment NetworkManager reports full internet connectivity, as
  // the stock update widget does, so a login or wake before Wi-Fi is up
  // doesn't wait out the retry. The timed retry stays for a GitHub that
  // fails while the network is up.
  readonly property bool online: Networking.connectivity === NetworkConnectivity.Full
  onOnlineChanged: {
    if (!root.online)
      return;
    retryTimer.stop();
    root.retryFailed();
    root.fetchReleases(false);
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
        root.scheduleRetry();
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
    // Forget the URL, so the retry reads it again.
    onExited: function (exitCode) {
      if (exitCode !== 0) {
        root.newsFetchedUrl = "";
        root.scheduleRetry();
      }
    }
  }

  FileView {
    id: seenFile

    path: root.stateDir + "/seen.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: {
      root.seen = N.parseSeen(text());
      root.markSeenReady();
    }
    onLoadFailed: {
      root.seen = ({});
      root.markSeenReady();
    }
    onFileChanged: reload()
  }

  BarIconButton {
    id: barButton

    anchors.fill: parent
    bar: root.bar
    // A font glyph like every other bar icon, so it takes the bar's own size
    // and centring: a circle that fills in eighths as you check items off.
    text: root.progressGlyph
    tooltipText: root.unseen > 0 ? strings.tn("bar.tooltipCount", root.unseen).arg(Commons.I18n.formatNumber(root.unseen)) : strings.t("bar.tooltip")

    onPressed: function (mouseButton) {
      if (mouseButton === Qt.RightButton)
        root.openNotes();
      else
        root.toggle();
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
        // In the panel's margin, clear of the rows and the header's buttons.
        ScrollBar.vertical: ScrollBar {
          id: panelScroll

          parent: keys
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.left: parent.right
          anchors.leftMargin: Style.space(3)
          padding: 0
          implicitWidth: Style.space(4)
          contentItem: Rectangle {
            implicitWidth: Style.space(4)
            radius: width / 2
            color: root.foreground
            opacity: panelScroll.pressed || panelScroll.hovered ? 0.7 : 0.35
          }
          // In sight whenever there is more to read, not only while moving.
          policy: panelFlick.contentHeight > panelFlick.height + 1 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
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
            trailingControl: Component {
              Row {
                id: heroControls

                readonly property var owner: popout.owner

                spacing: Style.space(8)

                Controls.Button {
                  id: readAll

                  enabled: heroControls.owner.seenReady && heroControls.owner.unseen > 0
                  text: strings.t("action.readAll")
                  implicitHeight: Style.space(34)
                  horizontalPadding: Style.space(10)
                  opacity: enabled ? 1 : 0.5
                  onClicked: {
                    if (heroControls.owner.unseen > 0)
                      heroControls.owner.toggleAll();
                  }

                  contentItem: Text {
                    text: readAll.text
                    color: heroControls.owner.accent
                    font.family: heroControls.owner.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                  }

                  background: Rectangle {
                    radius: Style.cornerRadius
                    color: Qt.rgba(heroControls.owner.accent.r, heroControls.owner.accent.g, heroControls.owner.accent.b, readAll.hovered ? 0.3 : 0.12)
                    border.width: readAll.hovered ? Math.max(1, Style.hoverBorderWidth) : 0
                    border.color: heroControls.owner.accent
                  }
                }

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
                      color: root.soft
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
          // A topic says how many changes it holds, as the collapsed
          // sections do.
          text: String(itemRow.item.title || "") + (itemRow.item.count > 0 ? " · " + Commons.I18n.formatNumber(itemRow.item.count) : "")
          textFormat: Text.PlainText
          color: itemRow.item.seen ? root.dim : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WordWrap
          maximumLineCount: itemRow.item.expanded ? 6 : 2
          elide: Text.ElideRight
        }

        // Collapsed: the first line of the detail.
        Text {
          Layout.fillWidth: true
          visible: !itemRow.item.expanded && text !== ""
          text: String(itemRow.item.detail || "").split("\n")[0].replace(/^\s*•\s*/, "")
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

        // A topic too long to show whole says what is left out.
        Text {
          Layout.fillWidth: true
          Layout.topMargin: Style.space(4)
          visible: !!itemRow.item.expanded && itemRow.item.hidden > 0
          text: visible ? strings.tn("item.hidden", itemRow.item.hidden).arg(Commons.I18n.formatNumber(itemRow.item.hidden)) : ""
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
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
  // foreground against the soft prose, so they can be picked out at a glance.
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
          color: root.soft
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
          color: root.soft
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
