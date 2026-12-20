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

  // Re-read from disk. file.text() alone returns what was loaded earlier, so a
  // change made elsewhere would otherwise go unseen.
  function freshLines() {
    file.reload()
    return rawLines(file.text())
  }

  // Ask for a reload; the list is redrawn from what the file holds once it has
  // loaded (FileView.onLoaded below), never from a read that may predate a write.
  function refresh() { file.reload() }

  function write(all) {
    file.setText(all.length ? all.join("\n") + "\n" : "")
    showLines(all)
  }

  function addNote(text) {
    var t = String(text || "").replace(/[\r\n]+/g, " ").trim().slice(0, root.maxNoteLength)
    if (!t) return false
    var all = freshLines()
    var stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm")
    all.push("[" + stamp + "] " + t)
    write(all)
    return true
  }

  // Deletes only the note that was selected. If the file no longer holds that
  // note on that line (it was edited elsewhere since the list was drawn), nothing
  // is deleted and the list is refreshed, so a stale selection never removes
  // another note.
  function deleteEntry(entry) {
    if (!entry) return false
    var all = freshLines()
    if (entry.idx < 0 || entry.idx >= all.length || all[entry.idx] !== entry.raw) {
      showLines(all)
      return false
    }
    all.splice(entry.idx, 1)
    write(all)
    return true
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
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: file.reload()
    onLoaded: root.showLines(root.rawLines(file.text()))
    Component.onCompleted: root.showLines(root.rawLines(file.text()))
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

    onOpenChanged: if (open) { root.refresh(); input.text = ""; list.currentIndex = -1; focusTimer.ticks = 0; focusTimer.restart(); input.forceActiveFocus() }
    Column {
      id: column
      width: parent.width
      spacing: Style.space(8)

      TextField {
        id: input
        width: parent.width
        placeholderText: strings.t("placeholder")
        maximumLength: root.maxNoteLength
        onAccepted: { if (root.addNote(text)) { text = ""; list.positionViewAtBeginning() } }
        Keys.onEscapePressed: root.close()
        Keys.onDownPressed: if (root.entries.length > 0) { list.currentIndex = 0; list.forceActiveFocus() }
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
              if (root.entries.length === 0) list.leaveToInput()
              else list.currentIndex = Math.min(row, root.entries.length - 1)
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
