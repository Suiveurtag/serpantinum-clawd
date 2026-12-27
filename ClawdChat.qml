import QtQuick

// Terminal chat with Clawd (opened by pet.chatOpen): last lines of the talk, a prompt, [look] and [clear].
// The answers come from the node sidecar through ClawdBrain.
FocusScope {
    id: chat
    required property var pet
    property var brain: null
    property Item anchor: null
    readonly property bool pending: !!brain && brain.asking
    property bool slow: false      // pending for a while: "thinking"
    readonly property int cols: 40
    readonly property int rowsShown: 8
    readonly property color accent: Clawd.theme.primary
    readonly property real cw: { metrics.height; return metrics.advanceWidth("m"); }   // again when the font changes
    readonly property string note: {
        const code = brain ? brain.failure : "";
        return !code || code === "stopped" ? "" : code === "signin" ? (Clawd.chatProvider === "codex" ? Clawd.t("chat.signin", "✗ sign in: codex login") : Clawd.t("chat.key", "✗ check the API key"))
            : code === "busy" ? Clawd.t("chat.busy", "… busy, try later") : code === "running" ? Clawd.t("chat.running", "… still thinking") : Clawd.t("chat.failed", "✗ failed");
    }
    // The last rows that fit, built from the end: the talk may be long.
    readonly property var lines: {
        let out = [];
        const width = (cols - 2) * cw;
        const add = (prefix, text, color) => { if (out.length < rowsShown) out = wrap(text, width).map((l, i) => ({ prefix: i ? "" : prefix, text: l, color })).concat(out); };
        if (note) out.push({ prefix: "", text: note, color: Clawd.theme.peach });
        else if (pending && slow && !brain.draft) out.push({ prefix: "", text: Clawd.t("chat.thinking", "… thinking"), color: Clawd.theme.subtext0 });
        if (brain && brain.draft) add("✻", brain.draft, Clawd.theme.text);
        const talk = brain ? brain.history : [];
        for (let i = talk.length - 1; i >= 0 && out.length < rowsShown; i--) add(talk[i].role === "user" ? ">" : "✻", talk[i].text, talk[i].role === "user" ? Clawd.theme.subtext0 : Clawd.theme.text);
        return out.slice(-rowsShown);
    }
    width: top.implicitWidth
    height: box.implicitHeight
    x: anchor && parent ? Math.max(8, Math.min(parent.width - width - 8, anchor.x + (anchor.width - width) / 2)) : 0
    y: anchor ? (anchor.y - height - 8 >= 8 ? anchor.y - height - 8 : anchor.y + anchor.height + 8) : 0

    // Measured, not counted: Chinese, Japanese or an emoji take more than one cell.
    function measure(text) { return /^[\x20-\x7e]*$/.test(text) ? text.length * cw : metrics.advanceWidth(text); }
    function wrap(text, width) {
        const out = [];
        for (const para of String(text).split("\n")) {
            let cur = "", space = false;
            // words, and one by one the characters of the scripts written without spaces
            for (let word of para.match(/[\u2e80-\u9fff\uac00-\ud7af\uf900-\ufaff\uff00-\uffef]|\s+|[^\s\u2e80-\u9fff\uac00-\ud7af\uf900-\ufaff\uff00-\uffef]+/g) || []) {
                if (/^\s/.test(word)) { space = true; continue; }
                const next = cur + (cur && space ? " " : "") + word;
                space = false;
                if (measure(next) <= width) { cur = next; continue; }
                if (cur) out.push(cur);
                cur = "";
                for (const c of word.match(/[\ud800-\udbff][\udc00-\udfff]|[^]/g)) {   // longer than a line: cut
                    if (cur && measure(cur + c) > width) { out.push(cur); cur = ""; }
                    cur += c;
                }
            }
            out.push(cur);
        }
        return out;
    }
    function clip(text, n) { text = String(text || ""); return text.length > n ? text.slice(0, n - 1) + "…" : text; }

    // What Clawd knows right now, for the model: no commands, no paths (targets are already short).
    function context() {
        const parts = ["time " + new Date().toLocaleTimeString(Qt.locale(), "HH:mm"), "mode " + pet.mode + (pet.mood ? " mood " + pet.mood : "")];
        const entries = Object.values(Clawd.sessions).sort((a, b) => b.last - a.last).slice(0, 8);
        if (!entries.length) parts.push("no agent sessions");
        for (const s of entries) {
            const q = [];
            if (Number.isFinite(s.ctx)) q.push("ctx " + Math.round(s.ctx) + "%");
            if (Number.isFinite(s.five_hour)) q.push("5h " + Math.round(s.five_hour) + "%");
            if (Number.isFinite(s.seven_day)) q.push("7d " + Math.round(s.seven_day) + "%");
            parts.push(clip(s.agent, 12) + " " + (s.phase === "work" ? "busy" : s.phase) + (s.tool ? " " + clip(Clawd.toolAnim(s.tool), 12) + " " + clip(s.tool, 24) : "")
                + (s.target ? " " + clip(s.target, 40) : "") + (q.length ? " (" + q.join(", ") + ")" : ""));
        }
        return parts.join("\n").slice(0, 4000);
    }
    function say(raw, look) {
        let text = String(raw).trim();
        if (/^\/look(\s|$)/.test(text)) { look = true; text = text.slice(5).trim(); }
        if (look && !text) text = Clawd.t("chat.look_question", "What do you see on my screen?");
        if (!text || pending || !brain) return;
        input.text = "";
        pet.chatPhase = "wait";
        brain.ask({ text, context: context(), look: !!look, output: Clawd.screenName, width: Math.round(chat.parent ? chat.parent.width * Screen.devicePixelRatio : 0), provider: Clawd.chatProvider, model: Clawd.chatModel, url: Clawd.chatUrl });
    }

    onPendingChanged: { slow = false; if (pending) slowTimer.restart(); else slowTimer.stop(); }
    Connections {
        target: chat.brain
        function onAnswered(ok) {
            if (!chat.visible) { if (!chat.pet.chatOpen) chat.pet.chatPhase = ""; return; }
            chat.pet.chatPhase = ok ? "talk" : "";
            if (ok) talkTimer.restart();
            input.forceActiveFocus();
        }
    }
    Timer { id: slowTimer; interval: 1800; onTriggered: chat.slow = true }
    Timer { id: talkTimer; interval: 2500; onTriggered: if (chat.pet.chatPhase === "talk") chat.pet.chatPhase = "" }
    onVisibleChanged: {
        if (visible) { if (brain) brain.load(); if (pending) pet.chatPhase = "wait"; input.forceActiveFocus(); }
        else {
            if (brain && !pending) brain.failure = "";
            if (pet.chatPhase !== "talk") pet.chatPhase = "";
        }
    }
    Keys.onEscapePressed: pet.chatOpen = false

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
            id: top
            text: "╭─ ✻ clawd " + "─".repeat(chat.cols - 8) + "╮"
            color: chat.accent
            font: metrics.font
        }
        Repeater {
            model: chat.rowsShown
            Item {
                id: line
                required property int index
                readonly property var row: chat.lines[index - (chat.rowsShown - chat.lines.length)] || null
                width: chat.width; height: metrics.height
                Text { text: "│"; color: chat.accent; font: metrics.font }
                Text { x: 2 * chat.cw; text: line.row ? line.row.prefix : ""; color: line.row ? line.row.color : chat.accent; font: metrics.font }
                Text {
                    x: 4 * chat.cw; width: (chat.cols - 2) * chat.cw; elide: Text.ElideRight
                    text: line.row ? line.row.text : ""; color: line.row ? line.row.color : chat.accent
                    font: metrics.font; textFormat: Text.PlainText
                }
                Text { x: (chat.cols + 3) * chat.cw; text: "│"; color: chat.accent; font: metrics.font }
            }
        }
        Item {
            width: top.implicitWidth; height: metrics.height
            Text { text: "│"; color: chat.accent; font: metrics.font }
            Text { x: 2 * chat.cw; text: ">"; color: chat.accent; font: metrics.font }
            TextInput {
                id: input
                objectName: "clawdChatInput"
                x: 4 * chat.cw; width: (chat.cols - 2) * chat.cw; height: parent.height
                font: metrics.font
                color: Clawd.theme.text
                selectionColor: chat.accent
                selectedTextColor: Clawd.theme.base
                maximumLength: 2000
                clip: true
                readOnly: chat.pending
                onAccepted: chat.say(text, false)
                Keys.onEscapePressed: chat.pet.chatOpen = false
            }
            Text { x: (chat.cols + 3) * chat.cw; text: "│"; color: chat.accent; font: metrics.font }
        }
        Item {
            width: top.implicitWidth; height: metrics.height
            Text { text: "│"; color: chat.accent; font: metrics.font }
            Text {
                id: look
                objectName: "clawdChatLook"
                x: 2 * chat.cw; text: "[" + Clawd.t("chat.look", "look") + "]"; font: metrics.font
                color: lookArea.containsMouse ? chat.accent : Clawd.theme.subtext0
                MouseArea { id: lookArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chat.say(input.text, true) }
            }
            Text {
                id: clear
                objectName: "clawdChatClear"
                x: look.x + look.implicitWidth + chat.cw; text: "[" + Clawd.t("chat.clear", "clear") + "]"; font: metrics.font
                color: clearArea.containsMouse ? chat.accent : Clawd.theme.subtext0
                MouseArea { id: clearArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (chat.brain) chat.brain.forget() }
            }
            Text { x: (chat.cols + 1) * chat.cw - implicitWidth; text: Clawd.t("chat.close", "esc close"); color: Clawd.theme.surface2; font: metrics.font }
            Text { x: (chat.cols + 3) * chat.cw; text: "│"; color: chat.accent; font: metrics.font }
        }
        Text {
            text: "╰" + "─".repeat(chat.cols + 2) + "╯"
            color: chat.accent
            font: metrics.font
        }
    }
}
