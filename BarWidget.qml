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
  // Non-empty lines of the file, oldest first. The file stays the source of truth.
  property var lines: []
  property bool popupOpen: false
  readonly property int maxNoteLength: 500

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Contract for hotkey routing (shell toggle / panel binding): open, close, opened.
  readonly property bool opened: popupOpen
  function open() { popupOpen = true }
  function close() { popupOpen = false }
  function closeForPopoutSwitch() { popupOpen = false }

  function parse(raw) {
    var out = []
    var all = String(raw || "").split("\n")
    for (var i = 0; i < all.length; i++) {
      var l = all[i].replace(/\r$/, "")
      if (l.trim().length > 0) out.push(l)
    }
    return out.slice(-1000)
  }

  function reload() { root.lines = parse(file.text()) }

  function save(newLines) {
    file.setText(newLines.length ? newLines.join("\n") + "\n" : "")
    root.lines = newLines
  }

  function addNote(text) {
    var t = String(text || "").replace(/[\r\n]+/g, " ").trim().slice(0, root.maxNoteLength)
    if (!t) return false
    reload()
    var stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm")
    save(root.lines.concat(["[" + stamp + "] " + t]))
    return true
  }

  function deleteAt(index) {
    reload()
    if (index < 0 || index >= root.lines.length) return
    var copy = root.lines.slice()
    copy.splice(index, 1)
    save(copy)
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
    onFileChanged: { reload(); }
    onLoaded: root.reload()
    Component.onCompleted: root.reload()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F039E}" + (root.lines.length > 0 ? " " + Commons.I18n.formatNumber(root.lines.length) : "")
    active: root.popupOpen
    tooltipText: strings.t("tooltip") + " (" + strings.tn("count", root.lines.length).arg(Commons.I18n.formatNumber(root.lines.length)) + ")"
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

    onOpenChanged: if (open) { root.reload(); input.text = ""; list.currentIndex = -1; focusTimer.ticks = 0; focusTimer.restart(); input.forceActiveFocus() }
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
        Keys.onDownPressed: if (root.lines.length > 0) { list.currentIndex = 0; list.forceActiveFocus() }
      }

      Text {
        visible: root.lines.length === 0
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
        visible: root.lines.length > 0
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
            if (row >= 0 && row < root.lines.length) {
              root.deleteAt(root.lines.length - 1 - row)
              if (root.lines.length === 0) list.leaveToInput()
              else list.currentIndex = Math.min(row, root.lines.length - 1)
            }
            event.accepted = true
          }
        }
        // Newest first; index maps back to the file line.
        model: root.lines.length
        delegate: Item {
          id: row
          required property int index
          readonly property int fileIndex: root.lines.length - 1 - index
          readonly property string line: root.lines[fileIndex] || ""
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
            onPressed: function(mouseButton) { root.deleteAt(row.fileIndex) }
          }
        }
      }
    }
  }
}
