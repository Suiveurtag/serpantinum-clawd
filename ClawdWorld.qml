import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "js/world.mjs" as World

// What Clawd knows of the desktop, in global logical px; the only owner of his Hyprland sockets (windows, cursor).
// Windows come from the raw socket (j/clients): Hyprland.toplevels keeps closed windows. Hyprland's raw events
// ask for them, plus a 3 s heartbeat, as dragging a floating window fires none. Polled only while his place depends on a window
// (pet.tracking): every 60 ms on one, 240 ms on his way. Low motion: events and heartbeat; asleep on the floor: events only.
// On another compositor there are no windows for him: he lives on the floor of his screen.
Scope {
    id: world
    property var pet: null
    readonly property bool hypr: Clawd.hypr
    readonly property bool live: Clawd.world
    readonly property bool asleep: !!pet && pet.asleep
    property var clients: []           // last j/clients
    property bool fed: false           // clients arrived at least once since the world was turned on
    property var wins: []              // World.windows: on screen, front first
    property var ledges: []            // World.ledges: window tops + one floor per display
    property var pointer: null         // global cursor
    property var shown: ({})           // id -> rect of the windows on screen at the last snapshot
    property var mapped: ({})          // id -> rect of every mapped window (open/close, whatever the workspace)
    property string focused: ""
    property var spaces: ({})          // display -> active workspace
    property bool primed: false        // first snapshot taken: later differences are events
    property var layerRects: []        // World.layers rects (global px): the shell's layer surfaces
    property var widgets: []           // the widgets among them 
    property var openLayers: []        // "monitor|namespace" of the layers that have a kind (bar popups, launcher...)
    property bool layersPrimed: false  // j/layers answered once: later differences are events
    property var bars: ({})            // display -> {x, y, w}: the bar's underside, where he can hang
    property var sides: ({})           // display -> World.sides: window edges he can climb
    property var fullscreen: ({})      // display -> true while a fullscreen window covers it
    property string clientBuffer: ""
    property string layerBuffer: ""
    property string cursorBuffer: ""
    // events that never move a window (the Claude Code spinner rewrites the kitty title all the time)
    readonly property var ignored: ["windowtitle", "windowtitlev2", "activelayout", "submap", "bell", "screencast", "screencastv2"]
    readonly property var displays: {
        const native = hypr ? Hyprland.monitors.values.map(m => ({ name: m.name, x: m.x, y: m.y,
            activeWorkspace: m.activeWorkspace ? { id: m.activeWorkspace.id } : null, lastIpcObject: m.lastIpcObject })) : [];
        const screens = Quickshell.screens.map(s => ({ name: s.name, x: s.x, y: s.y, width: s.width, height: s.height }));
        return World.monitors(screens, native);
    }
    signal windowOpened(string id, var rect)
    signal windowClosed(string id, var rect)
    signal focusMoved(string id)
    signal workspaceSwitched(string monitor)
    signal layerOpened(string ns, string monitor)
    signal layerClosed(string ns, string monitor)
    signal updated()

    function win(id) { return wins.find(w => w.id === id) || null; }
    function ledge(id) { return ledges.find(l => l.id === id) || null; }
    function sideOf(id, side) { for (const k of Object.keys(sides)) { const s = sides[k].find(s => s.id === id && s.side === side); if (s) return s; } return null; }

    // One j/clients request at a time; readClients() takes the snapshot.
    function fetch() { if (hypr && live && !clientSocket.connected) { clientSocket.connected = true; fetchGuard.restart(); } }
    function kick() { if (live && !debounce.running) debounce.start(); }

    function snapshot() {
        const ds = displays;
        let next = [];
        if (live) {
            const minimized = {};
            if (hypr) for (const t of Hyprland.toplevels.values) if (t && t.address && t.wayland && t.wayland.minimized) minimized["0x" + t.address.replace(/^0x/, "")] = true;
            next = World.windows(clients, ds, minimized);
        }
        const byId = {}, all = {};
        for (const w of next) byId[w.id] = { x: w.x, y: w.y, w: w.w, h: w.h, display: w.display };
        if (live) for (const c of clients) if (c && c.address && c.mapped !== false)
            all[c.address] = c.at && c.size ? { x: c.at[0], y: c.at[1], w: c.size[0], h: c.size[1] } : mapped[c.address] || {};
        const front = live ? clients.find(c => c && c.focusHistoryID === 0) : null;
        const focus = front ? front.address : "";
        const ws = {};
        for (const d of ds) ws[d.id] = d.workspace;
        if (JSON.stringify(next) !== JSON.stringify(wins)) wins = next;
        const flat = World.ledges({ wins: next, widgets, displays: ds, petW: pet ? pet.width : 0, petH: pet ? pet.height : 0 });
        if (JSON.stringify(flat) !== JSON.stringify(ledges)) ledges = flat;
        const fs = {}, bs = {}, sd = {};
        if (live) for (const c of clients) if (c && c.fullscreen && byId[c.address]) fs[byId[c.address].display] = true;
        for (const d of ds) {
            const b = live ? World.bar(d, null, { rects: layerRects }, !!fs[d.id]) : null;
            if (b) bs[d.id] = b;
            sd[d.id] = live ? World.sides(next, d, pet ? pet.height : 0) : [];
        }
        if (JSON.stringify(fs) !== JSON.stringify(fullscreen)) fullscreen = fs;
        if (JSON.stringify(bs) !== JSON.stringify(bars)) bars = bs;
        if (JSON.stringify(sd) !== JSON.stringify(sides)) sides = sd;
        const was = { shown, mapped, focused, spaces, primed };
        shown = byId; mapped = all; focused = focus; spaces = ws;
        primed = live && fed;
        if (was.primed && primed) {
            // a window really opened or closed (not just another workspace showing up), and only the visible ones
            const change = World.diff(was.mapped, all);
            for (const id of change.opened) if (byId[id]) windowOpened(id, byId[id]);
            for (const c of change.closed) if (was.shown[c.id]) windowClosed(c.id, was.shown[c.id]);
            if (focus && focus !== was.focused && byId[focus]) focusMoved(focus);
            for (const d of ds) if (was.spaces[d.id] !== undefined && was.spaces[d.id] !== d.workspace) workspaceSwitched(d.id);
        }
        updated();
    }

    onLiveChanged: {
        primed = false;
        fed = !hypr && clients.length > 0;
        layersPrimed = false;
        if (!live) { layerRects = []; widgets = []; openLayers = []; }
        Qt.callLater(snapshot);
        fetch();
        fetchLayers();
    }
    onDisplaysChanged: Qt.callLater(snapshot)
    Component.onCompleted: { snapshot(); fetch(); }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!event || world.ignored.indexOf(event.name) >= 0) return;
            world.kick();
            if (/^(openlayer|closelayer|monitor)/.test(event.name) && world.live && !layerDebounce.running) layerDebounce.start();
        }
    }
    Connections {
        target: world.pet
        function onHeightChanged() { Qt.callLater(world.snapshot); }
    }
    // Hyprland never answered: drop the socket so the next fetch can start
    Timer { id: fetchGuard; interval: 2000; onTriggered: { clientSocket.connected = false; world.clientBuffer = ""; } }
    // a burst of events -> one fetch
    Timer { id: debounce; interval: 40; onTriggered: world.fetch() }
    Timer {
        id: chase
        interval: world.pet && world.pet.riding ? 60 : 240; repeat: true
        running: world.hypr && world.live && !!world.pet && world.pet.tracking && !Clawd.lowMotion && !world.asleep
        onTriggered: world.fetch()
    }
    // the shell's layers (bar popups, launcher...): on layer and monitor events; every 2 s only while he stands on a widget, which
    // moves without one
    Timer { id: layerGuard; interval: 2000; onTriggered: { layerSocket.connected = false; world.layerBuffer = ""; } }
    Timer { id: layerDebounce; interval: 40; onTriggered: world.fetchLayers() }
    Timer { interval: 2000; repeat: true; running: world.hypr && world.live && !!world.pet && !!world.pet.support && world.pet.support.kind === "widget"; onTriggered: world.fetchLayers() }
    // the heartbeat; asleep, only on a window, so he still falls if it is dragged away
    Timer {
        interval: 3000; repeat: true
        running: world.hypr && world.live && !!world.pet && !chase.running && (!world.asleep || !!world.pet.support)
        onTriggered: world.fetch()
    }

    function readClients() {
        try {
            const list = JSON.parse(clientBuffer);
            clientBuffer = "";
            clientSocket.connected = false;
            fetchGuard.stop();
            if (!Array.isArray(list)) return;
            clients = list;
            fed = true;
            snapshot();
        } catch (error) { if (clientBuffer.length > 8388608) { clientBuffer = ""; clientSocket.connected = false; } } // The JSON may be split across reads.
    }
    Socket {
        id: clientSocket
        path: Hyprland.requestSocketPath
        parser: SplitParser { splitMarker: ""; onRead: data => { world.clientBuffer += data; world.readClients(); } }
        onConnectedChanged: {
            if (connected) { world.clientBuffer = ""; write("j/clients"); flush(); }
            else if (world.clientBuffer) world.readClients();
        }
    }

    function fetchLayers() { if (hypr && live && !layerSocket.connected) { layerSocket.connected = true; layerGuard.restart(); } }
    // A j/layers answer (or an injected one): rects, widgets, and what opened or closed since the last one.
    function applyLayers(json) {
        const l = World.layers(json, displays);
        const keys = [...new Set(l.rects.filter(r => World.layerKind(r.ns)).map(r => r.display + "|" + r.ns))];
        const was = openLayers, first = !layersPrimed, moved = JSON.stringify(l.rects) !== JSON.stringify(layerRects);
        layersPrimed = true;
        if (JSON.stringify(l.widgets) !== JSON.stringify(widgets)) widgets = l.widgets;
        if (JSON.stringify(keys) !== JSON.stringify(was)) openLayers = keys;
        if (moved) { layerRects = l.rects; Qt.callLater(snapshot); }
        if (first) return;
        const split = k => [k.slice(k.indexOf("|") + 1), k.slice(0, k.indexOf("|"))];
        for (const k of keys) if (was.indexOf(k) < 0) layerOpened(split(k)[0], split(k)[1]);
        for (const k of was) if (keys.indexOf(k) < 0) layerClosed(split(k)[0], split(k)[1]);
    }
    function readLayers() {
        try {
            const json = JSON.parse(layerBuffer);
            layerBuffer = "";
            layerSocket.connected = false;
            layerGuard.stop();
            applyLayers(json);
        } catch (error) { if (layerBuffer.length > 8388608) { layerBuffer = ""; layerSocket.connected = false; } } // The JSON may be split across reads.
    }
    Socket {
        id: layerSocket
        path: Hyprland.requestSocketPath
        parser: SplitParser { splitMarker: ""; onRead: data => { world.layerBuffer += data; world.readLayers(); } }
        onConnectedChanged: {
            if (connected) { world.layerBuffer = ""; write("j/layers"); flush(); }
            else if (world.layerBuffer) world.readLayers();
        }
    }

    function readCursor() {
        try {
            const p = JSON.parse(cursorBuffer);
            if (Number.isFinite(p.x) && Number.isFinite(p.y)) pointer = { x: p.x, y: p.y };
            cursorBuffer = "";
            cursorSocket.connected = false;
        } catch (error) { if (cursorBuffer.length > 4096) cursorBuffer = ""; } // The JSON may be split across reads.
    }
    Socket {
        id: cursorSocket
        path: Hyprland.requestSocketPath
        parser: SplitParser { splitMarker: ""; onRead: data => { world.cursorBuffer += data; world.readCursor(); } }
        onConnectedChanged: {
            if (connected) { world.cursorBuffer = ""; write("j/cursorpos"); flush(); }
            else if (world.cursorBuffer) world.readCursor();
        }
    }
    // the cursor is only followed from screen to screen, and glanced at: every 2 s is enough
    Timer {
        interval: 2000; repeat: true; triggeredOnStart: true
        running: world.hypr && world.live && !Clawd.lowMotion && !!world.pet && !world.asleep
        onTriggered: if (!cursorSocket.connected) cursorSocket.connected = true
    }
}
