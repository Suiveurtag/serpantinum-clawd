import QtQuick

// Left click on Clawd: his agent sessions as a terminal box, newest first. A click on a row follows it; a double click raises its terminal.
Item {
    id: journal
    required property var pet
    property Item anchor: null
    property real now: Date.now()
    readonly property int cols: 42
    readonly property var rows: Clawd.sessionChoices
    readonly property color accent: Clawd.theme.primary
    width: box.implicitWidth
    height: box.implicitHeight
    x: anchor && parent ? Math.max(8, Math.min(parent.width - width - 8, anchor.x + (anchor.width - width) / 2)) : 0
    y: anchor ? (anchor.y - height - 8 >= 8 ? anchor.y - height - 8 : anchor.y + anchor.height + 8) : 0

    function cell(text, n) { text = String(text || "—"); return text.length > n ? text.slice(0, n - 1) + "…" : text + " ".repeat(n - text.length); }
    function ago(since) {
        const s = Math.max(0, Math.round((now - since) / 1000));
        return s < 60 ? s + "s" : s < 3600 ? Math.floor(s / 60) + "m" : Math.floor(s / 3600) + "h";
    }
    function identity(s) {
        const id = s.isSubagent ? s.subId : s.key.slice(s.key.indexOf(":") + 1);
        const prefix = ({ claude: "Cl", codex: "Co", opencode: "OC", hermes: "He" })[s.agent] || "??";
        return prefix + (s.isSubagent ? "↳" : "-")
            + String(id || "").replace(/[\x00-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, "").slice(-5);
    }
    function sessionDescription(s) { return ({ claude: "Claude Code", codex: "Codex", opencode: "OpenCode", hermes: "Hermes" })[s.agent] + (s.isSubagent ? " " + Clawd.t("journal.subagent", "sub-agent") + " " + s.subType : " " + Clawd.t("journal.session", "session")) + " " + identity(s); }
    function line(s) {
        return (Clawd.followedSessionKey === s.key ? "●" : "○") + " " + ({ alert: "⚠", work: "✻", idle: "✓" })[s.phase] + " "
            + cell(identity(s), 8) + " " + cell(s.dir, 7) + " " + cell(s.isSubagent ? s.subType : s.tool, 7)
            + " " + cell(ago(s.since), 3) + " " + cell(Number.isFinite(s.ctx) ? Math.round(s.ctx) + "%" : "", 5);
    }

    Timer { interval: 1000; repeat: true; running: journal.visible; triggeredOnStart: true; onTriggered: journal.now = Date.now() }
    FontMetrics { id: metrics; font.family: "monospace"; font.pixelSize: Math.round(Clawd.s(14)) }
    Rectangle {
        anchors { fill: parent; leftMargin: metrics.averageCharacterWidth / 2; rightMargin: metrics.averageCharacterWidth / 2
            topMargin: metrics.height / 2; bottomMargin: metrics.height / 2 }
        color: Clawd.theme.base
        radius: 3
    }
    Column {
        id: box
        Text {
            readonly property string title: Clawd.t("journal.title", "sessions")
            text: "╭─ ✻ " + title + " " + "─".repeat(Math.max(1, journal.cols - 3 - title.length)) + "╮"
            color: journal.accent
            font: metrics.font
        }
        Text {
            visible: journal.rows.length === 0
            text: "│ " + journal.cell(Clawd.hooked ? Clawd.t("journal.empty", "no sessions") : Clawd.t("journal.unhooked", "no agent connected: see settings"), journal.cols) + " │"
            color: Clawd.theme.subtext0
            font: metrics.font
        }
        Item {
            visible: (journal.rows.length > 1 || !!Clawd.followedSessionKey)
            width: metrics.averageCharacterWidth * (journal.cols + 4)
            height: visible ? metrics.height : 0
            Accessible.role: Accessible.RadioButton
            Accessible.name: Clawd.t("journal.auto", "follow: auto")
            Accessible.checkable: true
            Accessible.checked: !Clawd.followedSessionKey
            activeFocusOnTab: true
            Keys.onReturnPressed: Clawd.selectSession("")
            Text {
                anchors.fill: parent
                text: "│ " + journal.cell((Clawd.followedSessionKey ? "○" : "●") + " " + Clawd.t("journal.auto", "follow: auto"), journal.cols) + " │"
                color: Clawd.followedSessionKey ? Clawd.theme.subtext0 : journal.accent
                font: metrics.font
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Clawd.selectSession("")
            }
        }
        // One click target per row: a click follows it, a double click raises its terminal.
        Repeater {
            model: journal.rows
            Item {
                id: sessionRow
                required property var modelData
                width: metrics.averageCharacterWidth * (journal.cols + 4)
                height: metrics.height
                Accessible.role: Accessible.RadioButton
                Accessible.name: journal.sessionDescription(sessionRow.modelData) + (Clawd.followedSessionKey === sessionRow.modelData.key ? ", " + Clawd.t("journal.followed", "followed") : "")
                Accessible.checkable: true
                Accessible.checked: Clawd.followedSessionKey === sessionRow.modelData.key
                activeFocusOnTab: true
                Keys.onReturnPressed: Clawd.selectSession(sessionRow.modelData.key)
                Text {
                    id: rowText
                    anchors.fill: parent
                    text: "│ " + journal.cell(journal.line(sessionRow.modelData), journal.cols) + " │"
                    color: sessionRow.modelData.phase === "alert" ? Clawd.theme.peach
                        : Clawd.followedSessionKey === sessionRow.modelData.key || hover.containsMouse ? journal.accent : Clawd.theme.subtext0
                    font: metrics.font
                }
                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Clawd.selectSession(sessionRow.modelData.key)
                    onDoubleClicked: { Clawd.focus(sessionRow.modelData.parentKey); journal.pet.journalOpen = false; }
                }
            }
        }
        Text {
            text: "╰" + "─".repeat(journal.cols + 2) + "╯"
            color: journal.accent
            font: metrics.font
        }
    }
}
