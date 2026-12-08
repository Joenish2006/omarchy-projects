import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Project progress tracker. Reads PROGRESS.md checklists from ~/Projects/*/
// (through scan.py; the folder is configurable) and shows them in a popup: your own order, the first five
// visible and the rest under "More", each expandable into a checklist that
// writes straight back to its PROGRESS.md (through toggle.py).
// The bar label shows the project at the top of your list.
//   Left click: popup   Middle click: edit the top project's PROGRESS.md
BarWidget {
  id: root
  moduleName: "joenish.projects"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string home: Quickshell.env("HOME") || ""
  // Settings, inline in this widget's bar entry in ~/.config/omarchy/shell.json:
  //   { "id": "joenish.projects", "projectsDir": "~/Code", "visibleCount": 5, "staleDays": 7 }
  readonly property string projectsRoot: {
    var dir = String(setting("projectsDir", "~/Projects")).trim()
    if (dir === "~" || dir.indexOf("~/") === 0) dir = home + dir.slice(1)
    return dir.replace(/\/+$/, "") || home + "/Projects"
  }
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/omarchy/joenish.projects"
  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, ""))
  readonly property int staleDays: Math.max(1, Number(setting("staleDays", 7)) || 7)
  readonly property int visibleCount: Math.max(1, Number(setting("visibleCount", 5)) || 5)

  property var projects: []          // as scanned, alphabetical
  property var order: []             // project ids, user's order
  property string expandedId: ""
  property bool showMore: false
  property bool popupOpen: false
  property bool baselineTaken: false
  property var completedPhases: ({})
  property real nowSec: Date.now() / 1000

  // Projects in the user's order; ones not placed yet go at the end,
  // most recently active first.
  readonly property var ordered: {
    var rank = {}
    for (var i = 0; i < order.length; i++) rank[order[i]] = i
    var list = projects.slice()
    list.sort(function(a, b) {
      var ra = rank[a.id] !== undefined ? rank[a.id] : 1e6
      var rb = rank[b.id] !== undefined ? rank[b.id] : 1e6
      return ra !== rb ? ra - rb : (b.lastActive - a.lastActive) || a.title.localeCompare(b.title)
    })
    return list
  }
  readonly property var primary: ordered.slice(0, visibleCount)
  readonly property var extra: ordered.slice(visibleCount)
  readonly property var topProject: ordered.length > 0 ? ordered[0] : null

  function close() { popupOpen = false }

  function percent(p) { return p && p.total > 0 ? Math.round(100 * p.done / p.total) : 0 }
  function daysIdle(p) { return Math.max(0, Math.floor((nowSec - p.lastActive) / 86400)) }
  function isStale(p) { return p.done < p.total && daysIdle(p) >= staleDays }
  function shortPhase(name) {
    var first = String(name || "").split(/\s+/)[0]
    return first.length > 0 && first.length <= 4 ? first : String(name || "").slice(0, 12)
  }

  // ------------------------------------------------------------ scanning

  function refresh() {
    nowSec = Date.now() / 1000
    if (scanProc.running) rescanPending = true
    else scanProc.running = true
  }
  property bool rescanPending: false

  function applyScan(output) {
    var parsed
    try { parsed = JSON.parse(String(output || "")) } catch (e) {
      console.warn("joenish.projects", "Bad scan output", e)
      return
    }
    var list = parsed && Array.isArray(parsed.projects) ? parsed.projects.slice(0, 50) : []
    checkMilestones(list)
    if (JSON.stringify(list) !== JSON.stringify(projects)) projects = list
  }

  // Notify when a phase goes from open to complete. The first scan only
  // records what is already complete, so a reload doesn't replay old wins.
  function checkMilestones(list) {
    var now = {}
    for (var i = 0; i < list.length; i++) {
      var p = list[i]
      for (var j = 0; j < (p.phases || []).length; j++) {
        var ph = p.phases[j]
        if (ph.total > 0 && ph.done === ph.total) {
          var key = p.id + "/" + ph.name
          now[key] = true
          if (baselineTaken && !completedPhases[key])
            notify(strings.t("notify.phaseDone").arg(ph.name), p.title)
        }
      }
    }
    completedPhases = now
    baselineTaken = true
  }

  // ------------------------------------------------------------ actions

  function notify(headline, body) {
    notifyProc.command = ["omarchy-notification-send", "-g", "\u{F0995}", "--", headline, body]
    notifyProc.running = true
  }

  function openFile(path) {
    if (!path) return
    editorProc.command = ["omarchy-launch-editor", path]
    editorProc.running = true
  }

  function setTask(project, task, done) {
    if (toggleProc.running) return
    toggleProc.command = ["python3", "-I", pluginDir + "/toggle.py", projectsRoot, project.file, String(task.line), done ? "1" : "0", task.text]
    toggleProc.running = true
  }

  function move(id, delta) {
    var ids = ordered.map(function(p) { return p.id })
    var i = ids.indexOf(id)
    var j = i + delta
    if (i < 0 || j < 0 || j >= ids.length) return
    ids[i] = ids[j]
    ids[j] = id
    order = ids
    saveState()
  }

  function saveState() {
    stateStore.setText(JSON.stringify({ order: order }) + "\n")
  }

  function togglePopup() {
    popupOpen = !popupOpen
    if (popupOpen) refresh()
  }

  // omarchy-shell joenish.projects toggle  (bindable to a hotkey)
  ShellIpc {
    target: "joenish.projects"
    function toggle(): void { root.broadcast("togglePopup") }
    function expand(id: string): void { root.expandedId = id; root.popupOpen = true; root.refresh() }
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: scanProc
    command: ["python3", "-I", root.pluginDir + "/scan.py", root.projectsRoot]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyScan(text)
    }
    onExited: if (root.rescanPending) { root.rescanPending = false; Qt.callLater(root.refresh) }
  }
  Process {
    id: toggleProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (text.trim() !== "") console.warn("joenish.projects", "toggle:", text.trim())
    }
    onExited: root.refresh()
  }
  Process { id: notifyProc }
  Process { id: editorProc }
  Process {
    command: ["mkdir", "-p", root.stateDir]
    running: true
    onExited: stateStore.reload()
  }

  // Remembers the list order between sessions.
  FileView {
    id: stateStore
    path: root.stateDir + "/state.json"
    printErrors: false
    onLoaded: {
      try {
        var s = JSON.parse(text())
        if (s && Array.isArray(s.order))
          root.order = s.order.filter(function(x) { return typeof x === "string" }).slice(0, 200)
      } catch (e) {}
    }
  }

  // Live update while editing the top project's checklist; the others
  // refresh when the popup opens and once a minute.
  FileView {
    path: root.topProject ? root.topProject.file : ""
    watchChanges: true
    printErrors: false
    onFileChanged: root.refresh()
  }

  Timer {
    interval: 60000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // ------------------------------------------------------------ bar label

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.topProject !== null && root.isStale(root.topProject)
    text: {
      var p = root.topProject
      if (!p) return "\u{F0995}"
      if (p.done >= p.total) return "\u{F0995} " + strings.t("bar.done").arg(p.title)
      return "\u{F0995} " + root.shortPhase(p.currentPhase) + " · " + Commons.I18n.formatNumber(root.percent(p)) + "%"
    }
    tooltipText: {
      var p = root.topProject
      if (!p) return strings.t("tooltip.empty").arg(root.projectsRoot)
      var lines = [p.title]
      if (p.next) lines.push(strings.t("tooltip.next").arg(p.next.text))
      if (root.isStale(p)) lines.push(strings.tn("tooltip.stale", root.daysIdle(p)).arg(Commons.I18n.formatNumber(root.daysIdle(p))))
      return lines.join("\n")
    }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.MiddleButton) root.openFile(root.topProject ? root.topProject.file : "")
      else {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen) root.refresh()
      }
    }
  }

  // ------------------------------------------------------------ popup

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  // A small clickable glyph (▲ ▼) that dims when it can't be used.
  component IconAction: Label {
    id: action
    property bool usable: true
    signal activated()
    elide: Text.ElideNone
    font.pixelSize: Style.font.bodySmall
    opacity: !usable ? 0.2 : (actionArea.containsMouse ? 1 : 0.55)
    MouseArea {
      id: actionArea
      anchors.fill: parent
      anchors.margins: -Style.space(3)
      hoverEnabled: true
      enabled: action.usable
      cursorShape: Qt.PointingHandCursor
      onClicked: action.activated()
    }
  }

  component ProgressBar: Rectangle {
    property real fraction: 0
    property color fill: Commons.Color.accent
    height: Style.space(6)
    radius: height / 2
    color: Qt.alpha(Commons.Color.popups.text, 0.15)
    Rectangle {
      width: parent.width * Math.max(0, Math.min(1, parent.fraction))
      height: parent.height
      radius: parent.radius
      color: parent.fill
      Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    }
  }

  // One project: header (name, %, reorder), bar, summary or full checklist.
  component ProjectRow: Column {
    id: row
    property var project
    property int index: 0
    readonly property bool expanded: root.expandedId === project.id
    readonly property bool stale: root.isStale(project)
    spacing: Style.space(4)

    Item {
      width: parent.width
      height: Math.max(nameLabel.implicitHeight, Style.space(16))

      Label {
        id: nameLabel
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - controls.width - Style.space(8)
        text: (row.expanded ? "▾ " : "▸ ") + row.project.title
        font.bold: true
        color: nameArea.containsMouse ? Commons.Color.accent : Commons.Color.popups.text
        MouseArea {
          id: nameArea
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.MiddleButton
          cursorShape: Qt.PointingHandCursor
          onClicked: function(mouse) {
            if (mouse.button === Qt.MiddleButton) root.openFile(row.project.file)
            else root.expandedId = row.expanded ? "" : row.project.id
          }
        }
      }

      Row {
        id: controls
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(8)
        Label {
          anchors.verticalCenter: parent.verticalCenter
          text: Commons.I18n.formatNumber(root.percent(row.project)) + "%"
          font.bold: true
          elide: Text.ElideNone
        }
        IconAction {
          anchors.verticalCenter: parent.verticalCenter
          text: "▲"
          usable: row.index > 0
          onActivated: root.move(row.project.id, -1)
        }
        IconAction {
          anchors.verticalCenter: parent.verticalCenter
          text: "▼"
          usable: row.index < root.ordered.length - 1
          onActivated: root.move(row.project.id, 1)
        }
      }
    }

    ProgressBar {
      width: parent.width
      fraction: row.project.total > 0 ? row.project.done / row.project.total : 0
      fill: row.stale ? Commons.Color.urgent : Commons.Color.accent
    }

    // Collapsed: where you are and what's next.
    Label {
      visible: !row.expanded
      width: parent.width
      font.pixelSize: Style.font.bodySmall
      opacity: 0.8
      text: {
        var p = row.project
        var parts = [p.currentPhase
          ? strings.t("row.phase").arg(p.currentPhase).arg(Commons.I18n.formatNumber(p.done)).arg(Commons.I18n.formatNumber(p.total))
          : strings.t("row.allDone")]
        var d = root.daysIdle(p)
        parts.push(d === 0 ? strings.t("row.activeToday") : strings.tn("row.idle", d).arg(Commons.I18n.formatNumber(d)))
        return parts.join(" · ")
      }
      color: row.stale ? Commons.Color.urgent : Commons.Color.popups.text
    }

    // Expanded: every phase and task, with checkboxes.
    Column {
      visible: row.expanded
      width: parent.width
      spacing: Style.space(2)
      topPadding: Style.space(4)

      Repeater {
        model: row.expanded ? row.project.phases : []
        delegate: Column {
          id: phaseCol
          required property var modelData
          width: parent.width
          spacing: Style.space(2)
          bottomPadding: Style.space(6)

          Label {
            width: parent.width
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            opacity: 0.9
            text: phaseCol.modelData.name + "  " + Commons.I18n.formatNumber(phaseCol.modelData.done) + "/" + Commons.I18n.formatNumber(phaseCol.modelData.total)
          }

          Repeater {
            model: phaseCol.modelData.tasks
            delegate: Item {
              id: taskRow
              required property var modelData
              width: phaseCol.width
              height: Math.max(taskText.implicitHeight, box.height) + Style.space(4)

              Rectangle {
                id: box
                anchors.left: parent.left
                anchors.leftMargin: Style.space(4)
                anchors.top: parent.top
                anchors.topMargin: Style.space(2)
                width: Style.space(12)
                height: width
                radius: Style.space(3)
                color: taskRow.modelData.done ? Commons.Color.accent : "transparent"
                border.width: 1
                border.color: taskRow.modelData.done ? Commons.Color.accent : Qt.alpha(Commons.Color.popups.text, taskArea.containsMouse ? 0.9 : 0.5)
                Label {
                  anchors.centerIn: parent
                  visible: taskRow.modelData.done
                  text: "✓"
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  color: Commons.Color.popups.background
                  elide: Text.ElideNone
                }
              }

              Label {
                id: taskText
                anchors.left: box.right
                anchors.leftMargin: Style.space(8)
                anchors.right: parent.right
                anchors.top: parent.top
                text: taskRow.modelData.text
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                font.pixelSize: Style.font.bodySmall
                font.strikeout: taskRow.modelData.done
                opacity: taskRow.modelData.done ? 0.5 : 0.95
              }

              MouseArea {
                id: taskArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.setTask(row.project, taskRow.modelData, !taskRow.modelData.done)
              }
            }
          }
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(380))
    contentHeight: popup.fittedContentHeight(Math.min(column.implicitHeight, Style.space(620)))

    Flickable {
      anchors.fill: parent
      contentWidth: width
      contentHeight: column.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: column
        width: parent.width
        spacing: Style.space(14)

        Label {
          width: parent.width
          text: strings.t("popup.title")
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Label {
          visible: root.projects.length === 0
          width: parent.width
          wrapMode: Text.Wrap
          elide: Text.ElideNone
          text: strings.t("popup.empty").arg(root.projectsRoot)
          opacity: 0.7
        }

        Repeater {
          model: root.primary
          delegate: ProjectRow {
            required property var modelData
            required property int index
            width: column.width
            project: modelData
            index: index
          }
        }

        // "More (n)" toggle for everything past the first five.
        Label {
          visible: root.extra.length > 0
          width: parent.width
          text: (root.showMore ? "▾ " : "▸ ") + strings.t("popup.more").arg(Commons.I18n.formatNumber(root.extra.length))
          opacity: moreArea.containsMouse ? 1 : 0.7
          MouseArea {
            id: moreArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.showMore = !root.showMore
          }
        }

        Repeater {
          model: root.showMore ? root.extra : []
          delegate: ProjectRow {
            required property var modelData
            required property int index
            width: column.width
            project: modelData
            index: index + root.visibleCount
          }
        }

        Label {
          width: parent.width
          visible: root.projects.length > 0
          font.pixelSize: Style.font.caption
          opacity: 0.5
          wrapMode: Text.Wrap
          elide: Text.ElideNone
          text: strings.t("popup.hint")
        }
      }
    }
  }
}
