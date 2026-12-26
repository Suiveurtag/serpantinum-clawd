import QtQuick
import Quickshell.Io
import qs.sdk

// Owns Clawd while he is awake: his body, what he sees, his windows and the socket the agent hooks write to.
// Asleep (setting "awake" off) everything but the hook socket is gone.
PluginMain {
    id: main
    readonly property var pet: life.item ? life.item.pet : null
    readonly property var world: life.item ? life.item.world : null
    readonly property var brain: chat.item
    property bool ready: false
    property bool alive: false

    // His windows open after his body exists, and close before it goes.
    function sync() {
        if (ready && Clawd.enabled) {
            leaving.stop();
            alive = true;
            plugin.windows.open("pet");
        } else {
            plugin.windows.close("pet");
            leaving.restart();
        }
    }
    // Hook scripts are copied to the data folder when an agent is connected: bring those copies to this version.
    function refreshHooks() {
        if (Clawd.hooked && Clawd.can("exec"))
            plugin.exec(["python3", Clawd.scripts + "/hooks.py", "refresh", "all", plugin.dataDir], code => { if (code !== 0) plugin.log.warn("the agent hooks could not be updated"); });
    }

    Component.onCompleted: Clawd.plugin = plugin
    onLoaded: { ready = true; sync(); refreshHooks(); }
    onUnloading: { ready = false; plugin.windows.close("pet"); Clawd.plugin = null; }
    Connections { target: Clawd; function onEnabledChanged() { if (main.ready) main.sync(); } }
    Timer { id: leaving; interval: 200; onTriggered: main.alive = false }

    Loader {
        id: life
        active: main.alive
        sourceComponent: Item {
            readonly property alias pet: body
            readonly property alias world: around
            ClawdWorld { id: around; pet: body }
            ClawdPet { id: body; world: around }
            ClawdEvents { pet: body }
        }
    }
    Loader { id: chat; active: main.ready && Clawd.enabled && Clawd.chat; sourceComponent: ClawdBrain {} }

    // One JSON object per line from scripts/hooks/*. Only while an agent is connected. After a reload the old shell unlinks the
    // socket when it closes, after the new one bound it: hence the delay.
    SocketServer {
        id: ingress
        active: false
        path: main.plugin ? main.plugin.runDir + "/clawd.sock" : ""
        handler: Socket { parser: SplitParser { onRead: line => Clawd.ingest(line) } }
    }
    Timer { interval: 1500; running: main.ready && Clawd.hooked; onTriggered: ingress.active = true }
    Connections { target: Clawd; function onHookedChanged() { if (!Clawd.hooked) ingress.active = false; } }

    Ipc {
        function toggle() { Clawd.save("awake", !Clawd.enabled); }
        function appear() { Clawd.save("awake", true); }
        function hide() { Clawd.save("awake", false); }
        function summon() { Clawd.command("summon", ""); }
        function play(name): string { return Clawd.play(String(name)); }
        function effort(agent, level): string { return Clawd.simulateEffort(agent, level); }
        function state(): string {
            const p = main.pet, w = main.world;
            return JSON.stringify({ awake: Clawd.enabled, mode: p ? p.mode : "", animation: p ? p.animation : "", act: p && p.act ? p.act.name : "", screen: Clawd.screenName, x: p ? Math.round(p.x) : 0, y: p ? Math.round(p.y) : 0,
                support: p ? p.support : null, activity: Clawd.activity, sessions: Object.keys(Clawd.sessions).length, windows: w ? w.wins.length : 0, ledges: w ? w.ledges.length : 0 });
        }
    }
}
