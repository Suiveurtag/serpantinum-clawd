import QtQuick
import Quickshell
import Quickshell.Io

// Clawd's chat sidecar (node brain.js): JSONL requests on stdin, deltas and results on stdout. Started on the first rpc.
// Main.qml only creates it while the chat is on and the "exec" permission is granted.
Scope {
    id: brain
    property var pending: ({})   // id -> {cb, until}
    property var queue: []       // lines written once the process is up
    property int serial: 0
    property int count: 0
    property int restarts: 0
    property bool wanted: false
    // The talk itself, shared by the panel of every screen and kept while it is closed.
    property var history: []       // [{role: "user" | "clawd", text}]
    property string draft: ""      // the answer streaming in
    property string failure: ""    // why the last question got no answer: signin | busy | stopped | running | failed
    property bool asking: false
    property string asked: ""      // the pending question, not in the sidecar's history yet
    property string askId: ""
    signal answered(bool ok)

    function load() {
        rpc("history", {}, d => {
            if (!d || !d.ok || !Array.isArray(d.history)) return;
            const list = d.history.map(h => ({ role: h.role === "user" ? "user" : "clawd", text: String(h.text || "") }));
            history = asking && asked ? list.concat([{ role: "user", text: asked }]) : list;
        });
    }
    function ask(args) {
        if (asking) return;
        draft = ""; failure = ""; asking = true; asked = args.text;
        history = history.concat([{ role: "user", text: asked }]);
        askId = rpc("send", args, d => {
            const forgotten = !asked;   // [clear] while it was coming
            asking = false; asked = ""; askId = ""; draft = "";
            if (forgotten) { answered(false); return; }
            if (d && d.ok) history = history.concat([{ role: "clawd", text: String(d.text || "") }]);
            else failure = d && d.code || "failed";
            answered(!!(d && d.ok));
        });
    }
    function forget() { rpc("forget", {}, () => {}); history = []; draft = ""; failure = ""; asked = ""; }

    // cb({ok, ...}) gets the result's data (or a synthetic failure); returns the request id.
    function rpc(method, args, cb, timeoutMs) {
        const id = "b" + (++serial);
        pending[id] = { cb, method, until: Date.now() + (timeoutMs || (method === "send" ? 95000 : 20000)) };
        count++;
        wanted = true;
        const line = JSON.stringify({ t: "chat.request", id, method, args: args || {} }) + "\n";
        if (proc.running) proc.write(line); else { queue.push(line); proc.running = true; }
        return id;
    }
    function finish(id, data) {
        const p = pending[id];
        if (!p) return;
        delete pending[id];
        count--;
        if (p.cb) p.cb(data);
    }
    function failAll(code) { for (const id of Object.keys(pending)) finish(id, { ok: false, error: code, code }); }
    function ingest(line) {
        let m = null;
        try { m = JSON.parse(line); } catch (error) { return; }
        restarts = 0;
        if (m.t === "chat.delta") { if (m.id === askId) draft += String(m.text || ""); }
        else if (m.t === "chat.result") finish(m.id, m.data || { ok: false, code: "failed" });
    }

    Process {
        id: proc
        command: ["node", Clawd.scripts + "/brain.js", Clawd.plugin ? Clawd.plugin.dataDir : ""]
        stdinEnabled: true
        stdout: SplitParser { onRead: line => brain.ingest(line) }
        stderr: SplitParser { onRead: line => { if (/error|exception|cannot|not found/i.test(line)) console.warn("Clawd brain:", line); } }
        onRunningChanged: if (running) { for (const l of brain.queue) write(l); brain.queue = []; }
        onExited: {
            brain.queue = [];
            brain.failAll("failed");
            if (brain.wanted && brain.restarts++ < 3) retry.start(); else brain.wanted = false;
        }
    }
    Timer { id: retry; interval: 5000; onTriggered: if (brain.wanted) proc.running = true }
    // request timeouts
    Timer {
        interval: 1000; repeat: true; running: brain.count > 0
        onTriggered: { const now = Date.now(); for (const id of Object.keys(brain.pending)) if (brain.pending[id].until < now) {
            const send = brain.pending[id].method === "send";
            brain.finish(id, { ok: false, error: "timeout", code: "failed" });
            if (send) brain.rpc("stop", { id }, () => {});  // the sidecar must abort the CLI too
        } }
    }
}
