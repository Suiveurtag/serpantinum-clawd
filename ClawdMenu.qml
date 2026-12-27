import QtQuick

// Right-click menu, drawn as a terminal box. Escape or an outside click (ClawdOverlay) closes it.
FocusScope {
    id: menu
    required property var pet
    property Item anchor: null
    property int current: 0
    readonly property var rows: (Clawd.chat ? ["talk"] : []).concat([pet.asleep ? "wake" : "sleep", "hide"]).concat(Clawd.can("exec") ? ["settings"] : [])
    readonly property var labels: ({ talk: Clawd.t("menu.talk", "talk"), wake: Clawd.t("menu.wake", "wake"),
        sleep: Clawd.t("menu.sleep", "sleep"), hide: Clawd.t("menu.hide", "hide"), settings: Clawd.t("menu.settings", "settings") })
    readonly property real cw: { metrics.height; return metrics.advanceWidth("m"); }   // again when the font changes
    readonly property int cols: rows.reduce((n, id) => Math.max(n, Math.ceil(metrics.advanceWidth(labels[id]) / cw) + 2), 12)
    readonly property color accent: Clawd.theme.primary
    width: box.implicitWidth
    height: box.implicitHeight
    x: anchor && parent ? Math.max(8, Math.min(parent.width - width - 8, anchor.x + (anchor.width - width) / 2)) : 0
    y: anchor ? (anchor.y - height - 8 >= 8 ? anchor.y - height - 8 : anchor.y + anchor.height + 8) : 0

    onVisibleChanged: if (visible) { current = 0; forceActiveFocus(); }
    Keys.onEscapePressed: pet.menuOpen = false
    Keys.onUpPressed: current = (current + rows.length - 1) % rows.length
    Keys.onDownPressed: current = (current + 1) % rows.length
    Keys.onReturnPressed: choose(current)
    Keys.onEnterPressed: choose(current)

    function choose(i) {
        pet.menuOpen = false;
        if (rows[i] === "talk") pet.chatOpen = true;
        else if (rows[i] === "sleep") pet.sleep();
        else if (rows[i] === "wake") pet.wake();
        else if (rows[i] === "hide") Clawd.save("awake", false);
        else Clawd.openSettings();
    }

    FontMetrics { id: metrics; font.family: "monospace"; font.pixelSize: Math.round(Clawd.s(14)) }
    Rectangle {
        // fills inside the glyph border: box-drawing strokes sit mid-cell
        anchors { fill: parent; leftMargin: metrics.averageCharacterWidth / 2; rightMargin: metrics.averageCharacterWidth / 2
            topMargin: metrics.height / 2; bottomMargin: metrics.height / 2 }
        color: Clawd.theme.base
        radius: 3
    }
    Column {
        id: box
        Text {
            text: "╭─ ✻ clawd " + "─".repeat(menu.cols - 8) + "╮"
            color: menu.accent
            font: metrics.font
        }
        Repeater {
            model: menu.rows
            Item {
                id: entry
                required property string modelData
                required property int index
                readonly property bool active: menu.current === index
                width: (menu.cols + 4) * menu.cw; height: metrics.height
                Text { text: "│"; color: menu.accent; font: metrics.font }
                Text { x: 2 * menu.cw; text: (entry.active ? "> " : "  ") + menu.labels[entry.modelData]; color: entry.active ? menu.accent : Clawd.theme.subtext0; font: metrics.font }
                Text { x: (menu.cols + 3) * menu.cw; text: "│"; color: menu.accent; font: metrics.font }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: menu.current = entry.index
                    onClicked: menu.choose(entry.index)
                }
            }
        }
        Text {
            text: "╰" + "─".repeat(menu.cols + 2) + "╯"
            color: menu.accent
            font: metrics.font
        }
    }
}
