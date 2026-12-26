import QtQuick
import Quickshell
import "js/world.mjs" as World

// What the shell tells Clawd, through the plugin API only: the music, notifications, mute, the battery, the weather, and the
// hour. Each part is null when its permission is off. Every event goes pet.shell(kind) -> js/mind.mjs -> a reaction, a mood
// or a bubble. Bubbles show the app name or the track title, never the text of a notification.
Scope {
    id: events
    property var pet: null
    readonly property var media: Clawd.plugin ? Clawd.plugin.media : null
    readonly property var system: Clawd.plugin ? Clawd.plugin.system : null
    readonly property var notifications: Clawd.plugin ? Clawd.plugin.notifications : null
    readonly property var weather: Clawd.plugin ? Clawd.plugin.weather : null
    readonly property var audio: Clawd.plugin ? Clawd.plugin.audio : null

    readonly property string sky: weather && weather.ready ? World.weatherKind(weather.code) : "other"
    readonly property bool wet: sky === "rain" || sky === "storm"
    readonly property bool snowing: sky === "snow"
    readonly property bool muted: !!audio && audio.muted
    readonly property bool charging: !!system && system.charging
    readonly property int battery: system ? system.battery : -1
    readonly property bool low: battery >= 0 && battery <= 15 && !charging
    readonly property string title: media ? String(media.title || "") : ""
    // music, not a video: browsers and video players do not make him dance
    readonly property var player: media ? media.active : null
    readonly property bool music: !!media && media.playing && !!player
        && !/firefox|zen|chrom|brave|vivaldi|opera|edge|mpv|vlc|celluloid|haruna|totem|plasma-browser/i.test([player.identity, player.desktopEntry].join(" "))
    readonly property bool grooving: music && !!pet && !Clawd.lowMotion && Clawd.reactions === "all" && !Clawd.activity
    readonly property int notified: notifications ? notifications.count : 0
    property int lastNotified: 0
    property bool primed: false        // the history and the current track are loaded: later changes are news

    function clean(text, n) { return Clawd.clip(String(text || "").replace(/[\x00-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, "").trim(), n); }
    function tell(kind, info, text, bubble) {
        if (!pet || !primed) return "none";
        const act = pet.shell(kind, info);
        if (act !== "none" && text) Clawd.say("shell:" + kind, bubble || "notif", text);
        return act;
    }

    Timer { interval: 3000; running: true; onTriggered: { events.lastNotified = events.notified; events.primed = true; events.refresh(); } }

    onNotifiedChanged: {
        const more = notified > lastNotified;
        lastNotified = notified;
        if (!more || !primed || !pet) return;
        const n = notifications.model.get(0);
        if (!n) return;
        const app = clean(n.appName, 24) || Clawd.t("bubble.notification", "notification"), urgency = Number(n.urgency);
        if (urgency >= 2) tell("notif_critical", {}, "! " + app);
        else if (urgency === 0) tell("notif", {}, "");
        else if (pet.notifWalk()) Clawd.say("shell:notif", "notif", "✉ " + app);
        else tell("notif", { chain: "read" }, "✉ " + app);
    }
    onMutedChanged: if (muted) tell("mute", {}, "")
    onChargingChanged: {
        if (pet && charging && battery >= 0) { pet.clearMood("exhausted"); tell("charging", {}, ""); }
        refresh();
    }
    onTitleChanged: if (title && music) tell("track", {}, "♪ " + clean(title, 26), "music")

    // Moods follow the battery and the weather and clear with them. js/mind.mjs may refuse one while he is busy: tried again
    // every few seconds, only while one is still waiting.
    function refresh() {
        if (!pet || !primed) return;
        if (Clawd.reactions === "off") pet.clearMood(pet.mood);
        if (!low) pet.clearMood("exhausted");
        if (!wet) pet.clearMood("rain");
        if (!snowing) pet.clearMood("snow");
        if (low && pet.mood !== "exhausted") tell("battery_low", {}, "");
        if (low && battery <= 5 && tell("battery_critical", {}, "") !== "none") pet.setMood("exhausted");
        if ((wet || snowing) && pet.mood === "") tell("rain", { mood: snowing ? "snow" : "rain" }, "");
        if (grooving) pet.groove(0); else pet.stopDance();
        const waiting = Clawd.reactions !== "off" && (low && pet.mood !== "exhausted" || (wet || snowing) && pet.mood === "")
            || grooving && pet.mode !== "dance" && !(pet.mode === "hang" && pet.animation === "swing");
        if (waiting) retry.start(); else retry.stop();
    }
    Timer { id: retry; interval: 4000; onTriggered: events.refresh() }
    onLowChanged: refresh()
    onSkyChanged: refresh()
    onGroovingChanged: refresh()
    Connections { target: Clawd; function onReactionsChanged() { events.refresh(); } }

    // On the hour he goes and chimes on a clock widget, if there is one on his screen.
    function untilHour() {
        const n = new Date(), ms = 3600000 - (n.getMinutes() * 60 + n.getSeconds()) * 1000 - n.getMilliseconds();
        return ms < 2000 ? ms + 3600000 : ms;   // a timer that fires a hair early waits for the next hour
    }
    Timer {
        interval: events.untilHour(); running: !!events.pet
        onTriggered: { if (new Date().getMinutes() === 0) events.pet.hourChime(); interval = events.untilHour(); restart(); }
    }
}
