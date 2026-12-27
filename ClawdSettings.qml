import QtQuick
import QtQuick.Layouts
import qs.sdk

// Settings, Plugins, Clawd, as a terminal: a monospace cell grid, box-drawing frames, ">" prompts and controls that invert under
// the pointer. Opening it only asks scripts/hooks.py which agents are
// connected; nothing is connected or sent before the user switches it on.
SettingsPage {
    id: page
    readonly property string wake: plugin.t("set.turn_on", "WAKE CLAWD UP")
    function word(value) {
        return ({ calm: plugin.t("set.calm", "calm"), normal: plugin.t("set.normal", "normal"), active: plugin.t("set.active", "active"),
            all: plugin.t("set.all", "all"), quiet: plugin.t("set.quiet", "quiet"), full: plugin.t("set.full", "full"), verbs: plugin.t("set.verbs", "short"), off: plugin.t("set.off", "off") })[value] || value;
    }
    readonly property bool canRun: Clawd.can("exec")
    readonly property bool canChat: canRun && Clawd.can("network")
    readonly property var agents: [
        { id: "claude", name: "Claude Code", key: "claude" }, { id: "codex", name: "Codex", key: "codex" }, { id: "opencode", name: "OpenCode", key: "opencode" }, { id: "hermes", name: "Hermes", key: "hermes" },
        { id: "statusline", name: plugin.t("set.stats", "Claude Code usage"), key: "stats" }
    ]
    property var connected: ({})     // agent id -> true | false, once known
    property string hookNote: ""
    property bool hookFailed: false
    property var hookQueue: []
    property bool hookBusy: false

    // scripts/hooks.py, one run at a time: they may edit the same file.
    function hook(action, agent) { hookQueue = hookQueue.concat([[action, agent]]); hookNext(); }
    function hookNext() {
        if (hookBusy || !hookQueue.length || !canRun) return;
        const [action, agent] = hookQueue[0];
        hookQueue = hookQueue.slice(1);
        hookBusy = true;
        plugin.exec(["python3", Clawd.scripts + "/hooks.py", action, agent, plugin.dataDir], (code, out) => {
            if (!page) return;
            let r = null;
            try { r = JSON.parse(out); } catch (error) {}
            hookBusy = false;
            const name = agents.find(a => a.id === agent).name;
            if (r && r.ok) {
                connected = Object.assign({}, connected, { [agent]: r.data.installed === true });
                const list = agents.map(a => a.id).filter(id => connected[id] === true || connected[id] === undefined && Clawd.hooks.indexOf(id) >= 0);
                if (JSON.stringify(list) !== JSON.stringify(Clawd.hooks)) Clawd.save("hooks", list);
                if (action !== "status") hookFailed = false;
                if (r.data.changed) hookNote = plugin.t("set.restart", "Start a new {name} session to apply it").replace("{name}", agent === "statusline" ? "Claude Code" : name);
            } else if (action !== "status") {
                connected = Object.assign({}, connected);   // the switch goes back
                hookFailed = true;
                hookNote = name + ": " + (r && r.error || plugin.t("set.hook_failed", "could not be changed"));
            }
            hookNext();
        });
    }
    Component.onCompleted: { for (const a of agents) hook("status", a.id); }
    Component.onDestruction: Clawd.effortPreview = null


    Rectangle {
        id: card
        readonly property bool animate: visible && !Clawd.lowMotion && width > 0 && Window.window !== null && Window.window.visible
        readonly property int px: Math.round(page.plugin.s(12))
        readonly property real cw: cell.advanceWidth
        readonly property real lh: metrics.height
        readonly property real rowH: Math.round(lh * 1.6)
        readonly property int cols: Math.max(36, Math.floor(width / cw) - 2)
        readonly property bool compact: cols < 100    // no room for the hints
        readonly property color accent: page.plugin.theme.peach
        readonly property color ink: page.plugin.theme.text
        readonly property color dim: page.plugin.theme.subtext0
        readonly property color faint: page.plugin.theme.overlay1
        readonly property var naps: [1, 2, 3, 5, 10, 15, 20, 30, 45, 60]
        property bool cursorOn: true
        // 0: folded down to the header while he is off; 1: every option unfolded
        property real open: Clawd.enabled ? 1 : 0
        readonly property bool folding: open > 0 && open < 1
        property int noiseTick: 0
        property real effortTime: 0
        property bool summoned: false
        Behavior on open { enabled: card.animate; NumberAnimation { duration: Clawd.enabled ? 700 : 560; easing.type: Easing.InOutQuad } }
        function setScale(value) { Clawd.save("scale", Math.max(2, Math.min(8, Math.round(value)))); }
        function nap(step) {
            const v = Clawd.sleepMinutes;
            const next = step > 0 ? naps.find(n => n > v) : naps.slice().reverse().find(n => n < v);
            if (next !== undefined) Clawd.save("sleep", next);
        }
        function summon() { Clawd.command("summon", ""); summoned = true; summonedTimer.restart(); }
        Layout.fillWidth: true
        implicitHeight: body.implicitHeight + lh * 1.5
        radius: page.plugin.theme.borderRadius
        color: page.plugin.theme.mantle

        TextMetrics { id: cell; text: "─"; font.family: "monospace"; font.pixelSize: card.px }
        FontMetrics { id: metrics; font.family: "monospace"; font.pixelSize: card.px }
        Timer { interval: 530; repeat: true; running: card.animate; onTriggered: card.cursorOn = !card.cursorOn }
        Timer { id: summonedTimer; interval: 2600; onTriggered: card.summoned = false }
        // the letters of the level under the pointer shimmer
        FrameAnimation { running: card.animate && Clawd.effortPreview !== null; onTriggered: card.effortTime += frameTime }
        // The rows of static at the edge of the fold: sparse at the top, solid where the card closes.
        function noise(rows, tick) {
            const shades = ["·.:'", "+*/<>{}", "░╌┼✻", "▒░#", "▓▒█"];
            let out = [];
            for (let r = 0; r < rows; r++) {
                let row = "";
                for (let c = 0; c < cols; c++) {
                    const roll = Math.random(), set = shades[r];
                    row += roll < (r + 1) / (rows + 0.5) ? set[(c + tick + Math.floor(roll * 97)) % set.length] : " ";
                }
                out.push(row);
            }
            return out.join("\n");
        }
        Column {
            id: body
            x: Math.round((card.width - card.cols * card.cw) / 2)
            y: Math.round(card.lh * 0.75)
            width: card.cols * card.cw

            Frame {
                id: header
                readonly property int frameH: Clawd.manifest ? Clawd.manifest.frame.h : 0
                title: "Clawd v1"
                // the button sits at the right of the header; a narrow card puts it underneath, centred
                readonly property bool stacked: card.cols < 84
                lines: stacked ? 9 : 5
                Item {
                    id: stage
                    y: card.lh
                    width: Math.ceil(sprite.width * (card.compact ? 1.5 : 2.4) / card.cw) * card.cw
                    height: 3 * card.lh
                    ClawdSprite {
                        id: sprite
                        // a little loop of what he does on the desktop; off, he naps in the card
                        readonly property var script: ["idle", "blink", "idle", "walk", "sit", "blink", "idle", "walk"]
                        property int beat: 0
                        readonly property string phase: !Clawd.enabled ? "sleep" : card.animate ? script[beat % script.length] : "idle"
                        anchors.bottom: parent.bottom
                        animation: phase
                        pixelScale: header.frameH > 0 ? Math.max(1, Math.min(4, Math.floor(3 * card.lh / header.frameH))) : 3
                        running: card.animate
                        onFinished: if (phase === "blink") beat++
                        onPhaseChanged: {
                            if (phase !== "walk") return stroll.stop();
                            mirrored = x > (stage.width - width) / 2;
                            stroll.to = mirrored ? 0 : stage.width - width;
                            stroll.duration = Math.max(1, Math.abs(stroll.to - x)) / ({calm: 30, normal: 60, active: 100}[Clawd.speed] || 60) * 1000 * 4 / pixelScale;
                            stroll.restart();
                        }
                        NumberAnimation { id: stroll; target: sprite; property: "x"; onFinished: sprite.beat++ }
                    }
                    Timer {
                        interval: 2400; repeat: true
                        running: card.animate && Clawd.enabled && !stroll.running
                        onTriggered: sprite.beat++
                    }
                }
                Column {
                    x: stage.width + 2 * card.cw
                    y: card.lh
                    width: (header.stacked ? parent.width : power.x - 2 * card.cw) - x
                    Row {
                        height: card.lh
                        T { text: "✻ "; color: card.accent; font.bold: true }
                        T { text: page.plugin.t("set.welcome", "Welcome to Clawd!"); font.bold: true }
                    }
                    T { width: parent.width; elide: Text.ElideRight; color: card.dim; height: card.lh; text: page.plugin.t("set.pal", "a small pixel pal for your desktop") }
                    T {
                        width: parent.width; elide: Text.ElideRight; height: card.lh
                        color: Clawd.enabled ? page.plugin.theme.green : card.faint
                        text: Clawd.enabled ? "● " + page.plugin.t("set.is_awake", "awake") + " · ×" + Clawd.scale + " · " + page.word(Clawd.speed)
                            : "○ " + page.plugin.t("set.is_hidden", "off, napping in this card")
                    }
                }
                Power {
                    id: power
                    x: header.stacked ? Math.round((parent.width - width) / 2) : parent.width - width - card.cw
                    y: (header.stacked ? 5 : 1) * card.lh
                    onActivated: Clawd.save("awake", !Clawd.enabled)
                }
            }
            // Everything below the header folds away while he is off, one text row at a time.
            Item {
                width: parent.width
                height: card.open >= 1 ? options.implicitHeight : Math.floor(options.implicitHeight * card.open / card.lh) * card.lh
                visible: card.open > 0
                enabled: Clawd.enabled
                clip: true
                Column {
                    id: options
                    width: parent.width

                    Head { text: page.plugin.t("set.look", "him") }
                    Line {
                        label: page.plugin.t("set.scale", "size")
                        Key { label: "◀"; accessibleName: page.plugin.t("set.smaller", "Smaller"); enabled: Clawd.scale > 2; onActivated: card.setScale(Clawd.scale - 1) }
                        T { text: " ×" + Clawd.scale + " "; font.bold: true }
                        Key { label: "▶"; accessibleName: page.plugin.t("set.larger", "Larger"); enabled: Clawd.scale < 8; onActivated: card.setScale(Clawd.scale + 1) }
                        T { text: "   " }
                        Repeater {
                            model: 7
                            Key {
                                required property int index
                                label: index + 2 <= Clawd.scale ? "█" : "░"
                                accessibleName: "×" + (index + 2)
                                selected: index + 2 <= Clawd.scale
                                idleColor: card.faint
                                tabStop: false
                                onActivated: card.setScale(index + 2)
                            }
                        }
                    }
                    Line { label: page.plugin.t("set.speed", "pace"); Pick { settingKey: "speed"; values: ["calm", "normal", "active"]; current: Clawd.speed } }
                    Line {
                        label: page.plugin.t("set.sleep", "nap after")
                        Key { label: "◀"; accessibleName: page.plugin.t("set.sooner", "Sooner"); enabled: Clawd.sleepMinutes > 1; onActivated: card.nap(-1) }
                        T { text: " " + Clawd.sleepMinutes + " min "; font.bold: true }
                        Key { label: "▶"; accessibleName: page.plugin.t("set.later", "Later"); enabled: Clawd.sleepMinutes < 60; onActivated: card.nap(1) }
                        Hint { text: "└ " + page.plugin.t("set.sleep_note", "of quiet, then zZ") }
                    }
                    Line {
                        label: page.plugin.t("set.outfit", "outfit")
                        Check { settingKey: "catboy"; on: Clawd.catboy; name: page.plugin.t("set.catboy", "cat ears") }
                        Dot {}
                        Check { settingKey: "christmas"; on: Clawd.christmas; name: page.plugin.t("set.christmas", "christmas") }
                        Hint { text: "└ " + page.plugin.t("set.outfit_note", "a Santa hat, and festive things to do") }
                    }
                    Line {
                        label: page.plugin.t("set.motion", "motion")
                        Check { settingKey: "lowMotion"; on: Clawd.lowMotion; name: page.plugin.t("set.low_motion", "reduced") }
                        Hint { text: "└ " + page.plugin.t("set.low_motion_note", "fewer animations, less work for the computer") }
                    }
                    Line {
                        label: page.plugin.t("set.summon", "summon")
                        Key { label: "[ " + page.plugin.t("set.summon_here", "call him here") + " ]"; onActivated: card.summon() }
                        Hint { visible: card.summoned; color: card.accent; text: "└ " + page.plugin.t("set.on_his_way", "on his way") }
                    }

                    Head { text: page.plugin.t("set.around", "around him") }
                    Line {
                        label: page.plugin.t("set.world", "world")
                        Check { settingKey: "world"; on: Clawd.world; name: page.plugin.t("set.windows", "windows") }
                        Dot { visible: Clawd.world }
                        Check { visible: Clawd.world; settingKey: "follow"; on: Clawd.follow; name: page.plugin.t("set.follow", "follow") }
                        Hint { text: "└ " + page.plugin.t("set.world_note", "sits on your windows, follows your pointer to other screens. Hyprland only") }
                    }
                    Line {
                        label: page.plugin.t("set.reactions", "reacts to")
                        Pick { settingKey: "reactions"; values: ["all", "quiet", "off"]; current: Clawd.reactions; names: ({ off: page.plugin.t("set.urgent", "urgent only") }) }
                        Hint { text: "└ " + ({ all: page.plugin.t("set.all_note", "music, notifications, new windows, weather, battery"), quiet: page.plugin.t("set.quiet_note", "weather, a low battery and song titles"),
                            off: page.plugin.t("set.urgent_note", "an almost empty battery and critical notifications") })[Clawd.reactions] }
                    }

                    Head { text: page.plugin.t("set.agents", "coding agents") }
                    Line {
                        label: page.plugin.t("set.hooks", "connect")
                        T { visible: !page.canRun; color: card.dim; text: page.plugin.t("set.no_exec", "needs the permission to run commands") }
                        Repeater {
                            model: page.canRun ? page.agents : []
                            Row {
                                id: agent
                                required property var modelData
                                required property int index
                                readonly property var linked: page.connected[modelData.id]
                                Dot { visible: agent.index > 0 }
                                Key {
                                    label: (agent.linked === undefined ? "[…] " : agent.linked ? "[x] " : "[ ] ") + agent.modelData.key
                                    accessibleName: agent.modelData.name
                                    checkable: true; checked: agent.linked === true
                                    enabled: agent.linked !== undefined && !page.hookBusy
                                    onActivated: page.hook(checked ? "uninstall" : "install", agent.modelData.id)
                                }
                            }
                        }
                    }
                    Say { visible: page.hookNote !== ""; color: page.hookFailed ? page.plugin.theme.red : card.accent; text: page.hookNote }
                    Say {
                        visible: page.canRun
                        text: page.plugin.t("set.agents_note", "he works along with them, and tells you when they are done or need you. stats: context, cost and limits, read from Claude Code's status line, yours is kept")
                    }
                    Say {
                        visible: page.canRun
                        text: page.plugin.t("set.agents_privacy", "this adds hooks to the agent's settings, after a backup. He sees which tool runs and on what (a file, a program or a site), never your prompts, answers or full commands. It stays on this computer, unless you switch the chat on")
                    }
                    Line {
                        label: page.plugin.t("set.thoughts", "thoughts")
                        Pick { settingKey: "thoughts"; values: ["full", "verbs", "off"]; current: Clawd.thoughts }
                        Hint { text: "└ " + page.plugin.t("set.thoughts_note", "above his head while an agent works") }
                    }
                    Line {
                        label: page.plugin.t("set.effort", "effort")
                        Check { settingKey: "effortColors"; on: Clawd.effortColors; name: page.plugin.t("set.colours", "colours") }
                        Hint { text: "└ " + page.plugin.t("set.effort_note", "tints him by the effort of the agent: point at a level to try it on him, click to switch it off") }
                    }
                    Repeater {
                        model: Clawd.effortColors ? [
                            { agent: "codex", levels: [["low", "Light"], ["medium", "Medium"], ["high", "High"], ["xhigh", "Extra High"], ["max", "Max"], ["ultra", "Ultra"], ["persistent", "Persistent ∞"]] },
                            { agent: "claude", levels: [["low", "Low"], ["medium", "Medium"], ["high", "High"], ["xhigh", "Xhigh"], ["max", "Max"], ["ultracode", "Ultracode"]] }
                        ] : []
                        Line {
                            id: levels
                            required property var modelData
                            label: "  " + modelData.agent
                            Repeater {
                                model: levels.modelData.levels
                                Row {
                                    id: level
                                    required property var modelData
                                    required property int index
                                    readonly property string agent: levels.modelData.agent
                                    readonly property string key: Clawd.effortKey(agent, modelData[0])
                                    readonly property bool on: Clawd.setting(key, true) !== false
                                    readonly property var look: Clawd.previewEffortStyle(agent, modelData[0] === "ultracode" ? "ultracode_workflow" : modelData[0])
                                    Dot { visible: level.index > 0 }
                                    Item {
                                        id: word
                                        implicitWidth: letters.width; implicitHeight: letters.height
                                        activeFocusOnTab: true
                                        function flip() { Clawd.save(level.key, !level.on); }
                                        Keys.onSpacePressed: flip()
                                        Keys.onReturnPressed: flip()
                                        Accessible.role: Accessible.CheckBox
                                        Accessible.name: level.agent + " " + level.modelData[1]
                                        Accessible.checkable: true
                                        Accessible.checked: level.on
                                        Row {
                                            id: letters
                                            Repeater {
                                                model: level.modelData[1].split("")
                                                T {
                                                    required property string modelData
                                                    required property int index
                                                    text: modelData; font.bold: true; font.strikeout: !level.on
                                                    color: level.on ? Clawd.effortLabelColor(level.look, index / Math.max(1, level.modelData[1].length - 1), point.containsMouse ? card.effortTime : 0, card.color) : card.faint
                                                }
                                            }
                                        }
                                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Math.max(1, Math.round(page.plugin.s(1))); visible: point.containsMouse || word.activeFocus; color: card.accent }
                                        MouseArea {
                                            id: point
                                            anchors.fill: parent; anchors.topMargin: -page.plugin.s(4); anchors.bottomMargin: -page.plugin.s(4)
                                            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onEntered: Clawd.effortPreview = level.look
                                            onExited: Clawd.effortPreview = null
                                            onClicked: word.flip()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Head { text: page.plugin.t("set.chat", "chat") }
                    Line {
                        label: page.plugin.t("set.talk", "talk")
                        Check { settingKey: "chat"; on: Clawd.chat; enabled: page.canChat; name: page.plugin.t("set.on", "on") }
                        Hint { text: "└ " + (page.canChat ? page.plugin.t("set.chat_hint", "double click him to chat") : page.plugin.t("set.no_chat", "needs the permissions network and run commands")) }
                    }
                    Say { visible: Clawd.chat; text: page.plugin.t("set.chat_note", "your message, the talk so far and what your agents are doing go to the provider below. A picture of your screen goes with it only when you click [look]") }
                    Line {
                        visible: Clawd.chat
                        label: page.plugin.t("set.provider", "provider")
                        Pick { settingKey: "chatProvider"; values: ["codex", "api", "local"]; current: Clawd.chatProvider }
                        Hint {
                            color: status.last && status.last.signedIn ? page.plugin.theme.green : card.dim
                            text: "└ " + ({ codex: page.plugin.t("set.codex_note", "ChatGPT, through Codex"), api: page.plugin.t("set.api_note", "any OpenAI-compatible API"), local: page.plugin.t("set.local_note", "Ollama or another server of yours") })[Clawd.chatProvider] + " · " + status.text_
                        }
                    }
                    // a field for each service, so that switching never carries an address or a model over to the other one
                    Repeater {
                        model: [{ id: "api", model: "gpt-4o-mini", url: "https://api.openai.com/v1" }, { id: "local", model: "llama3.2", url: "http://127.0.0.1:11434/v1" }]
                        Column {
                            id: service
                            required property var modelData
                            visible: Clawd.chat && Clawd.chatProvider === modelData.id
                            width: parent.width
                            Line {
                                label: page.plugin.t("set.model", "model")
                                Field { value: Clawd.chatSetting("chatModel", service.modelData.id); placeholder: service.modelData.model; onCommitted: text => Clawd.save("chatModel_" + service.modelData.id, text) }
                                Hint { text: "└ " + page.plugin.t("set.empty", "empty = default") }
                            }
                            Line {
                                label: page.plugin.t("set.url", "url")
                                Field { cells: 40; value: Clawd.chatSetting("chatUrl", service.modelData.id); placeholder: service.modelData.url; onCommitted: text => Clawd.save("chatUrl_" + service.modelData.id, text) }
                            }
                        }
                    }
                    Line {
                        visible: Clawd.chat && Clawd.chatProvider === "api"
                        label: page.plugin.t("set.key", "api key")
                        Field {
                            id: keyField
                            secret: true
                            placeholder: page.plugin.t("set.key_hint", "paste it, then Enter")
                            onCommitted: text => {
                                const brain = page.plugin.main ? page.plugin.main.brain : null;
                                keyField.input.text = "";
                                if (text && brain) brain.rpc("key", { key: text }, () => { if (status) status.check(); });
                            }
                        }
                        Hint { text: "└ " + page.plugin.t("set.key_note", "kept in a file only you can read") }
                    }

                    Item { width: 1; height: card.lh * 0.5 }
                    Frame {
                        T { text: ">"; color: card.accent; font.bold: true }
                        Rectangle {
                            x: 2 * card.cw; y: (card.lh - height) / 2
                            width: card.cw; height: Math.round(card.lh * 0.9)
                            color: card.ink
                            visible: card.cursorOn || !card.animate
                        }
                        T {
                            x: 4 * card.cw; width: parent.width - x; elide: Text.ElideRight
                            color: card.faint; text: page.plugin.t("set.try", "try:") + " serpantinum plugin ipc suiveurtag.clawd play cook"
                        }
                    }
                    T { x: 2 * card.cw; width: parent.width - x; elide: Text.ElideRight; color: card.faint; text: "? " + page.plugin.t("set.tips", "drag him and throw him · middle click to pet him · right click for his menu") }
                }
                T {
                    id: static_
                    visible: card.folding
                    anchors.bottom: parent.bottom
                    height: 5 * card.lh
                    lineHeightMode: Text.FixedHeight; lineHeight: card.lh
                    color: card.accent
                    text: visible ? card.noise(5, card.noiseTick) : ""
                }
                Timer { interval: 45; repeat: true; running: card.folding && card.animate; onTriggered: card.noiseTick++ }
            }
        }
        QtObject {
            id: status
            property var last: null
            readonly property string text_: !last ? page.plugin.t("set.checking", "Checking...")
                : last.provider === "codex" ? (last.signedIn ? page.plugin.t("set.signed_in", "Signed in") : page.plugin.t("set.sign_in", "Run codex login in a terminal first"))
                : last.signedIn ? page.plugin.t("set.ready", "Ready") : page.plugin.t("set.not_ready", "Not ready") + (last.note ? ": " + last.note : "")
            readonly property string config: [Clawd.chat, Clawd.chatProvider, Clawd.chatUrl, Clawd.chatModel, page.plugin && page.plugin.main && page.plugin.main.brain ? 1 : 0].join("\n")
            onConfigChanged: check()
            Component.onCompleted: check()
            function check() {
                last = null;
                const brain = Clawd.chat && page.plugin && page.plugin.main ? page.plugin.main.brain : null;
                if (brain) brain.rpc("status", { provider: Clawd.chatProvider, url: Clawd.chatUrl, model: Clawd.chatModel }, d => { if (status) status.last = d && d.ok ? d : { provider: Clawd.chatProvider, signedIn: false }; });
            }
        }
    }

    component T: Text {
        font.family: "monospace"
        font.pixelSize: card.px
        color: card.ink
        textFormat: Text.PlainText
    }
    // A ╭─╮ box sized in whole cells; children sit one cell in from the border.
    component Frame: Item {
        id: frame
        property int lines: 1
        property string title: ""
        default property alias content: inside.data
        readonly property int titleCells: title ? title.length + 2 : 0
        width: card.cols * card.cw
        height: (lines + 2) * card.lh
        T { color: card.accent; text: "╭───" + " ".repeat(frame.titleCells) + "─".repeat(Math.max(0, card.cols - 5 - frame.titleCells)) + "╮" }
        T { x: 5 * card.cw; text: frame.title; color: card.ink; font.bold: true }
        T { y: card.lh; color: card.accent; text: "│\n".repeat(frame.lines).trim(); lineHeightMode: Text.FixedHeight; lineHeight: card.lh }
        T { x: (card.cols - 1) * card.cw; y: card.lh; color: card.accent; text: "│\n".repeat(frame.lines).trim(); lineHeightMode: Text.FixedHeight; lineHeight: card.lh }
        T { y: (frame.lines + 1) * card.lh; color: card.accent; text: "╰" + "─".repeat(card.cols - 2) + "╯" }
        Item { id: inside; x: 2 * card.cw; y: card.lh; width: (card.cols - 4) * card.cw; height: frame.lines * card.lh }
    }
    // A one-line text field in the terminal style: underlined, commits on Enter or when it loses focus.
    component Field: Item {
        id: field
        property string value: ""
        property string placeholder: ""
        property bool secret: false
        property int cells: 24
        property alias input: edit
        signal committed(string text)
        implicitWidth: field.cells * card.cw
        implicitHeight: card.lh
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Math.max(1, Math.round(page.plugin.s(1))); color: edit.activeFocus ? card.accent : card.faint }
        T { visible: !edit.text && !edit.activeFocus; width: parent.width; elide: Text.ElideRight; color: card.faint; text: field.placeholder }
        TextInput {
            id: edit
            anchors.fill: parent
            text: field.value
            clip: true
            font.family: "monospace"
            font.pixelSize: card.px
            color: card.ink
            selectionColor: card.accent
            selectedTextColor: page.plugin.theme.base
            echoMode: field.secret ? TextInput.Password : TextInput.Normal
            maximumLength: 300
            selectByMouse: true
            onEditingFinished: field.committed(text.trim())
            Keys.onEscapePressed: { text = field.value; focus = false; }
        }
    }
    // A run of terminal text that is a button: inverted on hover, harder inverted while pressed.
    component Key: Item {
        id: key
        property string label
        property string accessibleName: label
        property bool selected: false
        property bool checkable: false
        property bool checked: false
        property bool tabStop: true
        property color idleColor: card.ink
        readonly property bool lit: enabled && (area.containsMouse || area.pressed)
        signal activated()
        implicitWidth: keyText.implicitWidth
        implicitHeight: keyText.implicitHeight
        activeFocusOnTab: enabled && tabStop
        Accessible.role: checkable ? Accessible.CheckBox : Accessible.Button
        Accessible.name: accessibleName
        Accessible.checkable: checkable
        Accessible.checked: checked
        Accessible.onPressAction: if (enabled) activated()
        Keys.onSpacePressed: activated()
        Keys.onReturnPressed: activated()
        Keys.onEnterPressed: activated()
        Rectangle { anchors.fill: parent; visible: key.lit; color: area.pressed ? card.ink : card.accent }
        Rectangle {
            anchors.bottom: parent.bottom; width: parent.width; height: Math.max(1, Math.round(page.plugin.s(1)))
            visible: key.activeFocus && !key.lit; color: card.accent
        }
        T {
            id: keyText
            text: key.label
            font.bold: key.selected
            color: key.lit ? page.plugin.theme.base : !key.enabled ? card.faint : key.selected ? card.accent : key.idleColor
        }
        MouseArea {
            id: area
            anchors.fill: parent; anchors.topMargin: -page.plugin.s(4); anchors.bottomMargin: -page.plugin.s(4)
            enabled: key.enabled; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: key.activated()
        }
    }
    // The power switch: a ╔═╗ block in the header, solid while he is off so it is the first thing seen.
    component Power: Item {
        id: power
        readonly property bool lit: area.containsMouse || activeFocus
        readonly property bool solid: !Clawd.enabled
        readonly property int cells: 30
        readonly property color glyphs: solid ? page.plugin.theme.base : card.accent
        readonly property string title: Clawd.enabled ? "■  " + page.plugin.t("set.turn_off", "SEND TO SLEEP")
            : card.cursorOn || !card.animate ? "▶  " + page.wake + "  ◀" : "▶   " + page.wake + "   ◀"
        signal activated()
        width: cells * card.cw
        height: 3 * card.lh
        scale: area.pressed ? 0.96 : 1
        activeFocusOnTab: true
        Accessible.role: Accessible.CheckBox
        Accessible.name: "Clawd"
        Accessible.checkable: true
        Accessible.checked: Clawd.enabled
        Accessible.onPressAction: activated()
        Keys.onSpacePressed: activated()
        Keys.onReturnPressed: activated()
        Keys.onEnterPressed: activated()
        Rectangle {
            anchors.fill: parent
            color: power.solid ? (power.lit ? Qt.lighter(card.accent, 1.12) : card.accent) : Qt.alpha(card.accent, power.lit ? 0.22 : 0.08)
        }
        T { color: power.glyphs; text: "╔" + "═".repeat(power.cells - 2) + "╗" }
        T { y: card.lh; color: power.glyphs; text: "║" }
        T { x: (power.cells - 1) * card.cw; y: card.lh; color: power.glyphs; text: "║" }
        T { y: 2 * card.lh; color: power.glyphs; text: "╚" + "═".repeat(power.cells - 2) + "╝" }
        T { anchors.centerIn: parent; color: power.glyphs; font.bold: true; text: power.title }
        Rectangle {
            anchors.fill: parent; anchors.margins: -Math.max(2, Math.round(page.plugin.s(3)))
            visible: power.activeFocus; color: "transparent"
            border.width: Math.max(1, Math.round(page.plugin.s(1))); border.color: card.ink
        }
        MouseArea {
            id: area
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: power.activated()
        }
    }
    // "> label   controls…", the prompt lights up with the row under the pointer.
    component Line: Item {
        id: line
        property string label
        default property alias content: controls.data
        width: parent ? parent.width : 0
        implicitHeight: card.rowH
        HoverHandler { id: hover }
        T { anchors.verticalCenter: parent.verticalCenter; text: ">"; color: hover.hovered ? card.accent : card.faint; font.bold: hover.hovered }
        T { id: name; x: 2 * card.cw; anchors.verticalCenter: parent.verticalCenter; text: line.label }
        Row { id: controls; x: 13 * card.cw; y: name.y }   // from the same top: a taller glyph in a hint must not lift the controls
    }

    // Pieces of a line: a dot between two controls, a remark at its end, a remark on lines of its own, a title.
    component Dot: T { text: " · "; color: card.faint }
    component Hint: T { property bool roomy: !card.compact; opacity: roomy ? 1 : 0; color: card.dim; leftPadding: 2 * card.cw }
    component Say: T { x: 13 * card.cw; width: parent.width - x - card.cw; bottomPadding: card.lh * 0.3; wrapMode: Text.WordWrap; color: card.dim }
    component Head: T { topPadding: card.lh * 0.8; bottomPadding: card.lh * 0.2; color: card.accent; font.bold: true }
    component Check: Key {
        property string settingKey
        property bool on: false
        property string name
        label: (on ? "[x] " : "[ ] ") + name
        accessibleName: name
        checkable: true; checked: on
        onActivated: Clawd.save(settingKey, !on)
    }
    component Pick: Row {
        id: pick
        property string settingKey
        property string current
        property var values: []
        property var names: ({})
        Repeater {
            model: pick.values
            Row {
                id: option
                required property string modelData
                required property int index
                Dot { visible: option.index > 0 }
                Key { label: pick.names[option.modelData] || page.word(option.modelData); selected: pick.current === option.modelData; onActivated: Clawd.save(pick.settingKey, option.modelData) }
            }
        }
    }
}
