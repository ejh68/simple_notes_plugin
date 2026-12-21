import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "eric.quicknotes"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string notesPath: Quickshell.env("HOME") + "/.quicknotes.txt"
  // What the popup shows: the newest notes, oldest first, each {raw, idx} where
  // idx is the note's line in the file. This is a view only: the display limit
  // never decides what gets stored. Every change re-reads the whole file and
  // writes all of it back, so notes beyond the limit are kept.
  property var entries: []
  // All notes in the file (non-empty lines), shown or not.
  property int total: 0
  property bool popupOpen: false
  readonly property int maxNoteLength: 500
  readonly property int displayLimit: 1000

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Contract for hotkey routing (shell toggle / panel binding): open, close, opened.
  readonly property bool opened: popupOpen
  function open() { popupOpen = true }
  function close() { popupOpen = false }
  function closeForPopoutSwitch() { popupOpen = false }

  // Last failure, shown in the popup. Empty when the previous change went through.
  property string status: ""
  // Edits run one at a time, in the order they were asked for.
  property bool busy: false
  property var queue: []
  property string stdinText: ""
  property var current: null
  signal added()
  signal addFailed()

  // Every line of the file, exactly as stored (blank lines and all), without the
  // empty piece a trailing newline leaves.
  function rawLines(text) {
    var all = String(text || "").split("\n")
    if (all.length > 0 && all[all.length - 1] === "") all.pop()
    return all
  }

  function noteText(raw) { return String(raw).replace(/\r$/, "") }

  function showLines(all) {
    var shown = []
    var count = 0
    for (var i = 0; i < all.length; i++) {
      if (all[i].trim().length === 0) continue
      count++
      shown.push({ raw: all[i], idx: i })
    }
    root.total = count
    root.entries = shown.slice(-root.displayLimit)
  }

  // The list only ever shows what a completed load returned (FileView.onLoaded
  // below). Nothing reads file.text() right after reload(), which may still
  // hold the previous contents.
  function refresh() { file.reload() }

  // Changes are made by one short shell command each, which reads the file
  // from disk at that moment, so they never work from a stale copy.
  //
  // Note text travels over stdin, never in the command line, so other local
  // users cannot see it in the process list. umask 077 makes a newly created
  // notes file (and the lock file) owner-only. Every change first takes an
  // exclusive flock on "<notes>.lock", so edits from any widget instance, or
  // anything else that uses the same lock, are applied one at a time.
  //
  // Add appends a single line and never rewrites the file.
  readonly property string addScript: "set -eu; umask 077; f=$1; IFS= read -r t || true; "
    + "exec 9>\"$f.lock\"; flock -w 3 9; "
    + "if [ -s \"$f\" ] && [ -n \"$(tail -c1 \"$f\")\" ]; then printf '\\n' >> \"$f\"; fi; "
    + "printf '%s\\n' \"$t\" >> \"$f\""
  // Delete removes line n+1 only if it still holds the expected text, and
  // replaces the file in one step. Exit 2: the note was no longer there.
  // Exit 4: the file changed while the copy was being made, so nothing is
  // replaced. An editor that does not take the lock can still save in the
  // instant between that last check and the rename; that cannot be closed
  // from outside the editor.
  readonly property string deleteScript: "set -eu; umask 077; f=$1; n=$2; IFS= read -r t || true; "
    + "exec 9>\"$f.lock\"; flock -w 3 9; [ -f \"$f\" ] || exit 3; "
    + "sig() { stat -c '%d:%i:%s:%y' \"$f\"; }; before=$(sig); "
    + "tmp=$(mktemp \"$f.XXXXXX\"); trap 'rm -f \"$tmp\"' EXIT; rc=0; "
    + "EXPECTED=$t awk -v n=\"$n\" 'BEGIN{e=ENVIRON[\"EXPECTED\"]; ok=0} "
    + "NR==n+1{ if ($0==e) ok=1; next } {print} END{ exit (ok ? 0 : 2) }' \"$f\" > \"$tmp\" || rc=$?; "
    + "[ \"$rc\" -eq 0 ] || exit \"$rc\"; [ \"$(sig)\" = \"$before\" ] || exit 4; "
    + "chmod --reference=\"$f\" \"$tmp\"; mv -f \"$tmp\" \"$f\""

  function addNote(text) {
    var t = String(text || "").replace(/[\r\n]+/g, " ").trim().slice(0, root.maxNoteLength)
    if (!t) return false
    var stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm")
    enqueue({ kind: "add", line: "[" + stamp + "] " + t })
    return true
  }

  // Deletes only the note that was selected, and only if the file still holds
  // it on that line. Otherwise nothing is deleted and an error is shown.
  function deleteEntry(entry) {
    if (!entry) return false
    enqueue({ kind: "delete", entry: entry })
    return true
  }

  function enqueue(op) {
    var q = root.queue.slice()
    q.push(op)
    root.queue = q
    next()
  }

  function next() {
    if (root.busy || root.queue.length === 0) return
    var q = root.queue.slice()
    var op = q.shift()
    root.queue = q
    root.busy = true
    root.current = op
    if (op.kind === "add")
      { root.stdinText = op.line; proc.command = ["sh", "-c", root.addScript, "sh", root.notesPath] }
    else
      { root.stdinText = op.entry.raw; proc.command = ["sh", "-c", root.deleteScript, "sh", root.notesPath, String(op.entry.idx)] }
    watchdog.restart()
    proc.running = true
  }

  // A change counts as saved only when its command exited cleanly. The list is
  // then redrawn from a fresh load of the file, not from what we meant to write.
  function finish(exitCode) {
    watchdog.stop()
    var op = root.current
    root.current = null
    root.busy = false
    if (exitCode === 0) {
      root.status = ""
      if (op && op.kind === "add") root.added()
    } else {
      root.status = (exitCode === 2 || exitCode === 4) ? strings.t("error.stale") : strings.t("error.write")
      if (op && op.kind === "add") root.addFailed()
    }
    file.reload()
    next()
  }

  Process {
    id: proc
    stdinEnabled: true
    onStarted: write(root.stdinText + "\n")
    onExited: function(exitCode, exitStatus) { root.finish(exitStatus === 0 ? exitCode : 1) }
  }

  // A change that never reports back is stopped and reported as failed.
  Timer {
    id: watchdog
    interval: 5000
    onTriggered: if (root.busy) proc.running = false
  }

  // The popup window gets keyboard focus a moment after it maps (the focus grab
  // takes over), so keep claiming focus for the input briefly instead of once.
  Timer {
    id: focusTimer
    interval: 40
    repeat: true
    property int ticks: 0
    onTriggered: {
      ticks++
      if (!root.popupOpen || ticks > 15) { stop(); return }
      if (!list.activeFocus) input.forceActiveFocus()
    }
  }

  FileView {
    id: file
    path: root.notesPath
    watchChanges: true
    printErrors: false
    onFileChanged: file.reload()
    onLoaded: root.showLines(root.rawLines(file.text()))
    onLoadFailed: function(error) { console.warn("quicknotes: could not read", root.notesPath, error) }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F039E}" + (root.total > 0 ? " " + Commons.I18n.formatNumber(root.total) : "")
    active: root.popupOpen
    tooltipText: strings.t("tooltip") + " (" + strings.tn("count", root.total).arg(Commons.I18n.formatNumber(root.total)) + ")"
    onPressed: function(mouseButton) { root.popupOpen = !root.popupOpen }
  }

  KeyboardPanel {
    id: popup
    focusTarget: input
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(420))
    contentHeight: popup.fittedContentHeight(column.implicitHeight, Style.space(480))

    onOpenChanged: if (open) { root.status = ""; root.refresh(); input.text = ""; list.currentIndex = -1; focusTimer.ticks = 0; focusTimer.restart(); input.forceActiveFocus() }
    Column {
      id: column
      width: parent.width
      spacing: Style.space(8)

      TextField {
        id: input
        width: parent.width
        placeholderText: strings.t("placeholder")
        maximumLength: root.maxNoteLength
        // Cleared only once the note is saved; kept if saving failed.
        property bool submitting: false
        property string submitted: ""
        onAccepted: {
          if (submitting) return
          if (root.addNote(text)) { submitting = true; submitted = text }
        }
        Connections {
          target: root
          function onAdded() {
            input.submitting = false
            if (input.text === input.submitted) input.text = ""
            list.positionViewAtBeginning()
          }
          function onAddFailed() { input.submitting = false }
        }
        Keys.onEscapePressed: root.close()
        Keys.onDownPressed: if (root.entries.length > 0) { list.currentIndex = 0; list.forceActiveFocus() }
      }

      Text {
        visible: root.status !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: root.status
        wrapMode: Text.Wrap
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Text {
        visible: root.entries.length === 0
        width: parent.width
        textFormat: Text.PlainText
        text: strings.t("empty")
        color: Commons.Color.popups.text
        opacity: 0.6
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        horizontalAlignment: Text.AlignHCenter
        topPadding: Style.space(8)
        bottomPadding: Style.space(8)
      }

      ListView {
        id: list
        width: parent.width
        height: Math.min(contentHeight, Style.space(360))
        visible: root.entries.length > 0
        clip: true
        spacing: Style.space(4)
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        highlightMoveDuration: 0
        highlightFollowsCurrentItem: true
        highlight: Rectangle {
          visible: list.activeFocus
          radius: Style.cornerRadius
          color: Commons.Color.popups.text
          opacity: 0.14
        }
        onCountChanged: { if (count === 0) leaveToInput(); else if (currentIndex >= count) currentIndex = count - 1 }
        function leaveToInput() { currentIndex = -1; input.forceActiveFocus() }
        Keys.onDownPressed: if (currentIndex < count - 1) currentIndex++
        Keys.onUpPressed: if (currentIndex > 0) currentIndex--; else leaveToInput()
        Keys.onEscapePressed: root.close()
        Keys.onTabPressed: leaveToInput()
        Keys.onPressed: function(event) {
          if (event.modifiers !== Qt.NoModifier && event.modifiers !== Qt.ShiftModifier) return
          if (event.key === Qt.Key_D || event.key === Qt.Key_Delete) {
            var row = list.currentIndex
            if (row >= 0 && row < root.entries.length) {
              root.deleteEntry(root.entries[root.entries.length - 1 - row])
            }
            event.accepted = true
          }
        }
        // Newest first.
        model: root.entries.length
        delegate: Item {
          id: row
          required property int index
          readonly property var entry: root.entries[root.entries.length - 1 - index]
          readonly property string line: entry ? root.noteText(entry.raw) : ""
          width: list.width
          height: Math.max(noteText.implicitHeight, del.implicitHeight) + Style.space(6)

          Text {
            id: noteText
            anchors.left: parent.left
            anchors.right: del.left
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: row.line
            wrapMode: Text.Wrap
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          WidgetButton {
            id: del
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            bar: root.bar
            text: "\u{F01B4}"
            tooltipText: strings.t("delete")
            onPressed: function(mouseButton) { root.deleteEntry(row.entry) }
          }
        }
      }
    }
  }
}
