pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "js/mind.mjs" as Mind
import "js/acts.mjs" as Acts
import "js/sleep.mjs" as Sleep
import "js/defaults.mjs" as Defaults
import "js/effort.mjs" as Effort

// Clawd's shared state: his settings, the agent sessions the hooks report, his bubbles. Main.qml gives it the plugin object
// (null while the plugin is off, which stops everything here).
QtObject {
    id: clawd
    property var plugin: null
    readonly property var theme: plugin ? plugin.theme : fallback
    readonly property QtObject fallback: QtObject {   // only for the moment between unloading and destruction
        readonly property color base: "#000000"; readonly property color mantle: "#000000"; readonly property color text: "#ffffff"
        readonly property color subtext0: "#ffffff"; readonly property color surface2: "#000000"; readonly property color peach: "#D97757"
        readonly property color primary: "#D97757"; readonly property color red: "#D97757"; readonly property string fontFamily: "monospace"
    }
    function s(px) { return plugin ? plugin.s(px) : px; }
    function t(key, text) { return plugin ? plugin.t(key, text) : text; }
    // A list of words in one translation, separated by |.
    function words(key, list) { return t(key, list.join("|")).split("|").map(w => w.trim()).filter(w => w); }
    function can(permission) { return !!plugin && plugin.permissions.has(permission); }
    function setting(key, or) { const v = plugin ? plugin.setting(key) : undefined; return v !== undefined ? v : or !== undefined ? or : Defaults.SETTINGS[key]; }
    function save(key, value) { if (plugin) plugin.setSetting(key, value); }
    function oneOf(key, list) { const v = setting(key); return list.indexOf(v) >= 0 ? v : Defaults.SETTINGS[key]; }
    function whole(key, min, max) { return Math.max(min, Math.min(max, Math.round(Number(setting(key))) || Defaults.SETTINGS[key])); }
    function openSettings() { if (can("exec")) plugin.exec(["serpantinum", "settings", "plugins"]); }

    readonly property bool enabled: !!plugin && setting("awake") === true
    readonly property int scale: whole("scale", 2, 8)
    // The specials were drawn on a finer grid (his body is 16 cells wide there, 13 in the pet's own strips): a smaller (fractional) pixel evens his size out.
    function unit(clip) { return clip && clip.file && clip.w && clip.h ? scale * 0.65 : scale; }
    readonly property string speed: oneOf("speed", ["calm", "normal", "active"])
    readonly property int sleepMinutes: whole("sleep", 1, 60)
    readonly property bool lowMotion: setting("lowMotion") === true
    // Thought line above his head while an agent works: full (verb + actions + stats), verbs, off.
    readonly property string thoughts: oneOf("thoughts", ["full", "verbs", "off"])
    // His windows and cursor come from Hyprland's own socket; on any other compositor he keeps to the floor.
    readonly property bool hypr: !Quickshell.env("NIRI_SOCKET") && Hyprland.requestSocketPath !== "" && can("compositor")
    // The windows around him (perching, peeking, exploring, window reactions); following the cursor to another screen.
    readonly property bool world: setting("world") === true
    readonly property bool follow: setting("follow") === true
    // Talk to him in a terminal panel (node sidecar). Off until the user turns it on.
    readonly property bool chat: setting("chat") === true && can("exec") && can("network")
    // Where his answers come from: codex (ChatGPT subscription), api (OpenAI-compatible hosted API), local (Ollama, llama.cpp, LM Studio...).
    // Each provider has its own model and address (chatModel_api, chatUrl_local...); empty = its default.
    readonly property string chatProvider: oneOf("chatProvider", ["codex", "api", "local"])
    function chatSetting(name, provider) { return provider === "codex" ? "" : String(setting(name + "_" + provider)); }
    readonly property string chatModel: chatSetting("chatModel", chatProvider)
    readonly property string chatUrl: chatSetting("chatUrl", chatProvider)
    readonly property bool catboy: setting("catboy") === true
    // Christmas: his Santa hat (over the catboy's ears too), festive working loops, fidgets and activities.
    readonly property bool christmas: setting("christmas") === true
    // The agents whose hooks are connected (scripts/hooks.py), as the settings page left them.
    readonly property var hooks: { const list = setting("hooks"); const out = []; for (let i = 0; list && i < list.length; i++) out.push(String(list[i])); return out; }
    readonly property bool hooked: hooks.length > 0
    // His body and the spinner line take the lead session's effort colour while it works (js/effort.mjs, shaders/tint.frag).
    readonly property bool effortColors: setting("effortColors") === true
    function effortKey(agent, effort) { return "effort_" + agent + "_" + String(effort || "").toLowerCase().replace(/[^a-z_]/g, ""); }
    function effortColorEnabled(agent, effort) { return effortColors && setting(effortKey(agent, effort), true) !== false; }
    // How much he reacts to the shell (music, notifications, volume...): all | quiet (urgent, bubbles, moods) | off (urgent only).
    readonly property string reactions: oneOf("reactions", ["all", "quiet", "off"])
    readonly property bool dnd: !!plugin && !!plugin.notifications && plugin.notifications.dnd
    readonly property string scripts: plugin ? plugin.path + "/scripts" : ""
    property string screenName: ""
    property int instances: 0
    property var manifest: null
    // Claude Code / Codex sessions from the hook socket (shell process only):
    // "agent:session_id" -> {agent, dir, phase, last, tool, target, pids, since, verb, verbAt, model, effort, ctx, cost, five_hour, seven_day};
    // Root tool/target = the last tool used and its short target; pids = the hook's ancestors; stats come from Claude's status line or Codex rollout.
    // subs maps each live sub-agent id to its own phase, tool, model, effort, pids and last reply tokens.
    // phase: work | alert | idle. Kept while Clawd is OFF so he shows the right state when he comes back.
    property var sessions: ({})
    property string followedSessionKey: ""
    readonly property string simulationKey: "clawd-simulation"
    // Everything derived from sessions is rebuilt in one pass, and only when sessions or verbs change.
    readonly property var sessionSnapshot: {
        const choices = [], byKey = {};
        for (const [key, s] of Object.entries(sessions)) {
            const own = Object.assign({ key, parentKey: key, isSubagent: false }, s);
            choices.push(own);
            for (const [id, sub] of Object.entries(s.subs || {})) if (!sub.ended) choices.push(Object.assign({}, s, sub, {
                key: "sub:" + key + ":" + id, parentKey: key, isSubagent: true, subId: id, subType: sub.type || "subagent",
                agent: s.agent, dir: s.dir, phase: sub.phase || (sub.ended ? "idle" : "work"),
                leadEligible: !!s.subOnly || !s.mainAt || Date.now() - s.mainAt >= 5000,
                tool: sub.tool || "", target: sub.target || "", pids: sub.pids && sub.pids.length ? sub.pids : s.pids,
                since: sub.since || sub.last, verb: sub.verb || s.verb || verbs[0], verbAt: sub.verbAt || sub.last,
                model: sub.model || sub.sub_model || s.model || "", effort: sub.effort || s.effort || "",
                ctx: Number.isFinite(sub.tokens) && Number.isFinite(s.ctx_size) && s.ctx_size > 0 ? sub.tokens / s.ctx_size * 100 : undefined,
                cost: undefined, five_hour: undefined, seven_day: undefined, subs: {}
            }));
        }
        choices.sort((a, b) => b.last - a.last);
        let alert = false, work = false, busy = 0, best = null;
        for (const s of choices) {
            byKey[s.key] = s;
            if (s.phase === "alert") alert = true;
            if (s.phase === "work") work = true;
            if (s.phase !== "idle") busy++;
            if (s.phase === "work" && !(s.isSubagent && !s.leadEligible) && (!best || s.last >= best.last)) best = s;
        }
        return { choices, byKey, alert, work, busy, best };
    }
    readonly property var sessionChoices: sessionSnapshot.choices
    function selectSession(key) { followedSessionKey = key && sessionSnapshot.byKey[key] ? key : ""; }
    function normalizeFollow() { if (followedSessionKey && !sessionSnapshot.byKey[followedSessionKey]) followedSessionKey = ""; }
    onSessionChoicesChanged: normalizeFollow()
    function simulateEffort(agent, level) {
        const aliases = { claude: "claude", "claude-code": "claude", codex: "codex", chatgpt: "codex", "chat-gpt": "codex", openai: "codex" };
        const selectedAgent = aliases[String(agent || "").trim().toLowerCase()];
        const selectedLevel = String(level || "").trim().toLowerCase();
        const key = selectedAgent + ":" + simulationKey;
        if (["clear", "auto", "off", "none"].indexOf(selectedLevel) >= 0) {
            const targets = selectedAgent ? [selectedAgent] : ["claude", "codex"], cleared = Object.assign({}, sessions);
            let count = 0;
            for (const target of targets) {
                const targetKey = target + ":" + simulationKey;
                if (!cleared[targetKey]) continue;
                delete cleared[targetKey]; count++;
                if (followedSessionKey === targetKey) followedSessionKey = "";
            }
            if (count) sessions = cleared;
            return count ? "simulation cleared" : "no simulation active";
        }
        if (!selectedAgent) return "unknown agent: " + String(agent || "") + " (use claude or codex)";
        const levels = selectedAgent === "claude" ? ["default", "low", "medium", "high", "xhigh", "max", "ultracode"] : ["default", "low", "medium", "high", "xhigh", "max", "ultra", "persistent"];
        if (levels.indexOf(selectedLevel) < 0) return "unknown " + selectedAgent + " effort: " + selectedLevel + " (use " + levels.join(", ") + ", or clear)";
        const now = Date.now(), next = Object.assign({}, sessions);
        next[key] = { agent: selectedAgent, dir: "clawd simulation", phase: "work", last: now, tool: "", target: "",
            pids: [], since: now, verb: pick(verbs), verbAt: now, model: "simulation", effort: selectedLevel, simulated: true, subs: {} };
        sessions = next;
        followedSessionKey = key;
        return "simulating " + (selectedAgent === "codex" ? "ChatGPT/Codex" : "Claude") + " effort " + selectedLevel;
    }
    // Quota windows are tracked per provider and window, independently of sessions.
    property var quotas: ({})
    property var observed: ({})
    property bool petAsleep: false    // set by the mounted ClawdPet: no polling while he sleeps
    property var bubble: null      // {key, kind: permission | done | waiting | error, text}
    property int staleMs: 120000     // a session quiet for this long is looked at: see purge
    readonly property int subMs: 3600000   // a sub-agent quiet for this long is gone (its SubagentStop was lost)
    property real checkedAt: 0
    readonly property var verbs: words("verbs", Defaults.VERBS)   // the spinner line over his head
    readonly property string activity: {
        if (followedSessionKey) {
            const selected = sessionChoice(followedSessionKey);
            return selected && selected.phase === "alert" ? "alert" : selected && selected.phase === "work" ? "work" : "";
        }
        return sessionSnapshot.alert ? "alert" : sessionSnapshot.work ? "work" : "";
    }
    // The selected session, or the most recently active Claude-first session; it supplies his colour, loop and thought line.
    readonly property var lead: followedSessionKey ? sessionChoice(followedSessionKey) : sessionSnapshot.best
    readonly property string workAnim: toolAnim(lead ? lead.tool : "")
    readonly property bool strained: !!lead && (lead.ctx >= 80 || lead.five_hour >= 90)
    readonly property real effortSpeed: lead ? effortRate(lead.effort) : 1
    // {mode, color} while the lead session works (more than one sub-agent running makes Claude "fake ultracode"), else null.
    readonly property var effortStyle: lead && effortColorEnabled(lead.agent, lead.effort) && activity === "work" ? Effort.style(lead.agent, lead.effort, subList(lead).length) : null
    property var effortPreview: null
    readonly property var displayedEffortStyle: effortPreview || effortStyle
    function previewEffortStyle(agent, level) {
        return agent === "claude" && level === "ultracode" ? Effort.style(agent, "high", 2) : Effort.style(agent, level === "ultracode_workflow" ? "ultracode" : level, 0);
    }
    function previewEffort(agent, level) { effortPreview = previewEffortStyle(agent, level); }
    function effortLabelColor(style, position, time, background) { return Effort.readable(Effort.labelColor(style, position, time), String(background)); }
    function effortColor(step) { return Effort.textColor(effortStyle, step); }
    function effortSparks() { return Effort.sparks(effortStyle); }
    function effortShift(style) { return Effort.shift(style); }
    function effortSmash(style) { return Effort.smash(style); }
    readonly property bool thinking: thoughts !== "off" && activity === "work" && !!lead
    readonly property int busyCount: sessionSnapshot.busy
    readonly property bool anyWorking: sessionSnapshot.work

    function sessionChoice(key) { return sessionSnapshot.byKey[key] || null; }

    // Claude Code, Codex, OpenCode and Hermes tool names -> his working loop; anything else (MCP...) types.
    function toolAnim(tool) {
        const t = String(tool || "");
        if (["Read", "NotebookRead", "view_image"].indexOf(t) >= 0) return "read";
        if (["Bash", "BashOutput", "KillShell", "exec_command", "write_stdin", "shell", "local_shell"].indexOf(t) >= 0) return "bash";
        if (["Grep", "Glob", "LS", "ToolSearch"].indexOf(t) >= 0) return "search";
        if (["WebFetch", "WebSearch", "web_search"].indexOf(t) >= 0) return "web";
        if (["Task", "Agent", "spawn_agent"].indexOf(t) >= 0) return "task";
        if (["TodoWrite", "update_plan"].indexOf(t) >= 0) return "todo";
        if (["Edit", "Write", "MultiEdit", "NotebookEdit", "apply_patch"].indexOf(t) >= 0) return "edit";
        return "work";
    }
    function effortRate(effort) {
        const v = ({ low: 0.75, medium: 1, high: 1.25, xhigh: 1.5, max: 1.5, persistent: 1.5 })[effort];
        return typeof v === "number" ? v : 1;
    }
    function roll() { return Math.random(); }
    function pick(list) { return list[Math.min(list.length - 1, Math.floor(roll() * list.length))]; }
    // name or one of its "_2", "_3"... variants (every one the manifest has), at random. At Christmas its festive ones ("xmas_" + name,
    // and their own "_2"...) join in, and come up more often than not.
    function variants(name) {
        const all = [name];
        if (manifest) for (let i = 2; manifest.animations[name + "_" + i]; i++) all.push(name + "_" + i);
        return all.concat(festive(name));
    }
    function festive(name) {
        const all = [], base = "xmas_" + name;
        if (christmas && manifest && manifest.animations[base]) {
            all.push(base);
            for (let i = 2; manifest.animations[base + "_" + i]; i++) all.push(base + "_" + i);
        }
        return all;
    }
    function variant(name) {
        const extra = festive(name);
        return extra.length && roll() < 0.6 ? pick(extra) : pick(variants(name).filter(n => extra.indexOf(n) < 0));
    }

    // Thought line pieces, pure so they can be checked without waiting.
    function clip(text, n) { text = String(text); return text.length > n ? text.slice(0, Math.max(0, n - 1)) + "…" : text; }
    function elapsed(ms) {
        const s = Math.max(0, Math.floor(ms / 1000)), pad = n => (n < 10 ? "0" : "") + n;
        return s < 60 ? s + "s" : s < 3600 ? Math.floor(s / 60) + "m " + pad(s % 60) + "s" : Math.floor(s / 3600) + "h " + pad(Math.floor(s / 60) % 60) + "m";
    }
    function actionText(s) { return s && s.tool ? clip(s.target ? s.tool + " " + s.target : s.tool, 40) : ""; }
    // "claude-sonnet-5-5" -> "Sonnet 5.5"; other ids as they are.
    function modelName(id) {
        const m = /^claude-(opus|sonnet|haiku)-(\d+)-(\d+)(?:-\d{8})?$/.exec(String(id || ""));
        return m ? m[1][0].toUpperCase() + m[1].slice(1) + " " + m[2] + "." + m[3] : String(id || "");
    }
    // The running sub-agents of session s (SubagentStop leaves a short tombstone that only blocks late hooks).
    function subList(s) { return Object.values((s && s.subs) || {}).filter(v => !v.ended); }
    // The sub-agent of session s that moved last (its stats known, not stale), or null.
    function activeSub(s) {
        let best = null;
        for (const sub of subList(s)) if ((sub.model || Number.isFinite(sub.tokens)) && (!best || sub.last >= best.last)) best = sub;
        // a sub-agent in one long reply fires no hooks for a while: kept until its SubagentStop (or subMs, as pruned in ingest)
        return best && Date.now() - best.last < subMs ? best : null;
    }
    // What the info cycle can show for a session, strained values flagged. With sub-agents running, one more entry gives
    // their count with the model and context (last reply's input tokens over the window) of the one that moved last.
    function infos(s) {
        if (!s) return [];
        const out = [], pct = v => Math.round(v) + "%", sub = activeSub(s), count = subList(s).length;
        if (s.model) out.push({ text: s.model + (s.effort ? " · " + s.effort : ""), warn: false });
        if (Number.isFinite(s.ctx)) out.push({ text: "ctx " + pct(s.ctx), warn: s.ctx >= 80 });
        if (s.isSubagent && Number.isFinite(s.tokens)) out.push({ text: t("info.tokens", "{n}k tokens").replace("{n}", Math.round(s.tokens / 1000)), warn: false });
        if (!s.isSubagent && count > 0) {
            const subCtx = sub && Number.isFinite(sub.tokens) && s.ctx_size > 0 ? sub.tokens / s.ctx_size * 100 : undefined;
            out.push({ text: (count > 1 ? t("info.subagents", "{n} sub-agents") : t("info.subagent", "{n} sub-agent")).replace("{n}", count) + (sub && sub.model ? " · " + modelName(sub.model) : "") + (Number.isFinite(subCtx) ? " · ctx " + pct(subCtx) : ""),
                       warn: Number.isFinite(subCtx) && subCtx >= 80 });
        }
        if (Number.isFinite(s.cost)) out.push({ text: "$" + s.cost.toFixed(2), warn: false });
        if (Number.isFinite(s.five_hour)) out.push({ text: "5h " + pct(s.five_hour) + (Number.isFinite(s.seven_day) ? " · 7d " + pct(s.seven_day) : ""), warn: s.five_hour >= 90 });
        return out;
    }
    // The i-th info to show; warnings win over everything else.
    function nextInfo(s, i) {
        const all = infos(s), warn = all.filter(x => x.warn), pool = warn.length ? warn : all;
        return pool.length ? pool[i % pool.length] : null;
    }
    // {text, warn, suffix} for mode, lead session s, clock now and a flash/info override; null = nothing to show.
    function thought(mode, s, now, extra) {
        if (!s || mode === "off") return null;
        if (extra && mode === "full") return { text: clip(extra.text, 40), warn: !!extra.warn, suffix: "" };
        const suffix = " " + elapsed(now - s.since);
        return { text: clip((s.verb || verbs[0] || "Thinking") + "…", 40 - suffix.length), warn: false, suffix };
    }
    signal command(string name, string arg)

    function mounted() { instances++; }
    function unmounted() { instances = Math.max(0, instances - 1); }

    // One hook line. The socket is a trust boundary: parse defensively, whitelist, cap, never execute.
    function ingest(line) {
        if (!enabled) return;
        let e;
        try { e = JSON.parse(line); } catch (error) { return; }
        if (!e || typeof e !== "object" || ["claude", "codex", "opencode", "hermes"].indexOf(e.agent) < 0 || typeof e.event !== "string") return;
        const key = e.agent + ":" + (typeof e.session_id === "string" && e.session_id ? e.session_id.slice(0, 80) : "default");
        const next = Object.assign({}, sessions);
        const was = next[key];
        // control characters and bidi overrides out of everything shown
        const str = (v, n) => typeof v === "string" ? v.replace(/[\x00-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, "").slice(0, n) : "";
        const dir = str(e.dir, 40) || (was ? was.dir : "");
        const where = dir || e.agent;
        const pids = Array.isArray(e.pids) ? e.pids.filter(p => Number.isInteger(p) && p > 1).slice(0, 16) : [];
        const proc = /^\d{1,10}:\d{1,20}:\d{1,20}$/.test(e.proc) ? e.proc : "";   // the agent's process, "pid:start time:pid namespace"
        const now = Date.now();
        const model = str(e.model, 40);
        const effort = str(e.effort, 16);   // Codex hooks read it from the rollout; Claude's comes with the Status line
        const sid = typeof e.agent_id === "string" ? e.agent_id.replace(/[^\w-]/g, "").slice(0, 80) : "";  // set when the hook fired inside a sub-agent
        // stats, verb and target carry over; extra overrides
        const set = (phase, tool, fresh, extra) => {
            next[key] = Object.assign({ target: "" }, was, { agent: e.agent, dir, phase, last: now, tool: tool !== undefined ? tool : was ? was.tool : "",
                pids: pids.length ? pids : was ? was.pids : [], since: !fresh && was ? was.since : now }, model ? { model } : {}, effort ? { effort } : {}, proc ? { proc } : {}, extra || {});
        };
        let react = "";
        switch (e.event) {
        case "SessionStart":
            // Claude starts the session again after each compaction (source "compact"): no greeting then
            react = was && was.compacting ? "" : "wave";
            if (was && (model || was.compacting)) set(was.phase, undefined, false, { compacting: false });
            break;
        case "UserPromptSubmit": set("work", "", true, { target: "", verb: pick(verbs), verbAt: now }); react = variant("think"); dismiss(key); break;
        case "PreCompact": set(was ? was.phase : "work", undefined, false, { compacting: true }); react = "compact"; break;
        case "PreToolUse":
        case "PostToolUse":
        case "PostToolUseFailure": {
            // Claude's async hooks may land after Stop: only a new prompt revives an idle session,
            // or a sub-agent still running in the background (it wakes him until its SubagentStop).
            const running = sid && was && was.subs && was.subs[sid] && !was.subs[sid].ended;
            if (was && was.phase === "idle" && !running) { set("idle"); break; }
            const wake = !!was && was.phase === "idle";
            // The lead thread plays its own tool; a sub-agent's takes over once the lead thread has been quiet for 5 s.
            const takes = !sid || wake || Date.now() - (was && was.mainAt || 0) >= 5000;
            set("work", takes && typeof e.tool_name === "string" ? e.tool_name.slice(0, 40) : undefined, wake,
                Object.assign(sid ? (wake ? { subOnly: true } : {}) : { mainAt: now, subOnly: false }, takes && e.event === "PreToolUse" ? { target: str(e.target, 24) } : {}));
            dismiss(key, "permission");
            if (e.event === "PostToolUseFailure") react = "oops";
            break;
        }
        case "Notification":
            if (e.notification_type === "permission_prompt") { set("alert"); say(key, "permission", "⚠ " + t("bubble.permission", "permission") + " · " + where); }
            else if (["idle_prompt", "agent_needs_input"].indexOf(e.notification_type) >= 0) {
                // idle_prompt: back at its prompt, which is all an interrupted turn says (it fires no Stop)
                const rests = e.notification_type === "idle_prompt" && !sid && !subList(was).length;
                if (was) set(rests ? "idle" : was.phase);
                if (rests) dismiss(key, "permission");
                if (!bubble || bubble.kind !== "permission") say(key, "waiting", "… " + t("bubble.waiting", "waiting") + " · " + where);
            } else return;
            break;
        case "Stop":
            if (sid) { if (was) set(was.phase); break; }
            react = was && was.phase !== "idle" && now - was.since >= 180000 ? "celebrate" : variant("happy");  // long turns get confetti
            set("idle"); say(key, "done", "✓ " + t("bubble.done", "done") + " · " + where);
            break;
        case "StopFailure":
            if (sid) { if (was) set(was.phase); react = "sad"; say(key, "error", "✗ " + t("bubble.error", "error") + " · " + where); break; }
            set("idle"); react = "sad"; say(key, "error", "✗ " + t("bubble.error", "error") + " · " + where); break;
        case "Status": {
            // the status line relay: stats only, never a phase change (an unknown session starts idle)
            const s = Object.assign({ agent: e.agent, phase: "idle", last: now, tool: "", target: "", pids, since: now }, was, { dir });
            if (pids.length) s.pids = pids;
            if (proc) s.proc = proc;
            if (model) s.model = model;
            if (str(e.effort, 16)) s.effort = str(e.effort, 16);
            for (const k of ["ctx", "ctx_size", "cost", "five_hour", "seven_day", "five_hour_resets", "seven_day_resets"]) if (typeof e[k] === "number" && Number.isFinite(e[k])) s[k] = e[k];
            if (was && Number.isFinite(was.cost) && Number.isFinite(s.cost) && Math.floor(s.cost / 5) > Math.floor(was.cost / 5)) react = "coin";
            updateQuotas(e.agent, e);
            if (e.session_id === "rate-limits") return;   // codex_limits.py: a reading of the limits, not a session
            // status refreshes are frequent: no churn when nothing moved
            if (!react && was && Object.keys(s).length === Object.keys(was).length && Object.keys(s).every(k => JSON.stringify(s[k]) === JSON.stringify(was[k]))) return;
            next[key] = s;
            break;
        }
        case "SubagentStart":
        case "SubagentStop": {
            // the sub-agent's own entry is written below; an untracked session starts idle, as with a status line.
            // The last sub-agent of a session that only it kept awake puts him back to sleep.
            const others = Object.entries((was && was.subs) || {}).filter(([k, v]) => k !== sid && !v.ended);
            if (was && e.event === "SubagentStop" && was.subOnly && !others.length) set("idle");
            else if (was) set(was.phase);
            break;
        }
        case "Interrupt": if (sid) { if (was) set(was.phase); } else { set("idle"); dismiss(key); } break;
        case "SessionEnd": delete next[key]; dismiss(key); break;
        default: return;
        }
        // Keep each child agent's own loop and state so it can be followed independently of its parent.
        if (sid) {
            const base = next[key] || { agent: e.agent, dir, phase: "idle", last: now, tool: "", target: "", pids, since: now };
            const subs = Object.assign({}, base.subs), old = subs[sid];
            if (!(old && old.ended && e.event !== "SubagentStart" && e.event !== "SubagentStop")) {
                let phase = old ? old.phase : "work", since = old && old.since || now;
                let tool = old ? old.tool : "", target = old ? old.target : "";
                let verb = old && old.verb || pick(verbs), verbAt = old && old.verbAt || now;
                if (["SubagentStart", "UserPromptSubmit"].indexOf(e.event) >= 0) {
                    phase = "work"; since = now; tool = ""; target = ""; verb = pick(verbs); verbAt = now;
                } else if (["PreToolUse", "PostToolUse", "PostToolUseFailure"].indexOf(e.event) >= 0) {
                    if (phase === "idle") since = now;
                    phase = "work";
                    if (e.event === "PreToolUse") { tool = str(e.tool_name, 40); target = str(e.target, 24); }
                } else if (e.event === "Notification") {
                    if (e.notification_type === "permission_prompt") phase = "alert";
                } else if (["Stop", "StopFailure", "SubagentStop", "Interrupt"].indexOf(e.event) >= 0) phase = "idle";
                const child = Object.assign({}, old, { type: str(e.agent_type, 40) || old && old.type || "subagent", last: now, phase, since, tool, target,
                    verb, verbAt, pids: pids.length ? pids : old && old.pids || base.pids || [],
                    agent: e.agent, dir },
                    str(e.sub_model, 40) ? { model: str(e.sub_model, 40) } : model ? { model } : {},
                    effort ? { effort } : {}, Number.isFinite(e.sub_tokens) ? { tokens: e.sub_tokens } : {});
                if (e.event === "SubagentStop") child.ended = now;
                else delete child.ended;
                subs[sid] = child;
            }
            const live = Object.entries(subs).filter(([, v]) => v.ended ? now - v.ended < 30000 : now - v.last < subMs).sort((a, b) => b[1].last - a[1].last).slice(0, 12);
            next[key] = Object.assign({}, base, { subs: live.reduce((o, [k, v]) => Object.assign(o, { [k]: v }), {}) });  // no Object.fromEntries in QML's engine
        }
        sessions = next;
        if (react) command("react", react);
    }
    function saveQuotas(next) {
        if (JSON.stringify(next) === JSON.stringify(quotas)) return;
        quotas = next;
        save("quotas", next);
    }
    function updateQuotas(agent, e) {
        const next = Object.assign({}, quotas), seen = Object.assign({}, observed), events = [], now = Date.now() / 1000;
        for (const w of ["five_hour", "seven_day"]) {
            const used = e[w], key = agent + ":" + w, was = next[key];
            if (!Number.isFinite(used)) continue;
            const resets = Number.isFinite(e[w + "_resets"]) ? e[w + "_resets"] : (was ? was.resets : 0);
            if (was && resets && was.resets && resets < was.resets) continue;
            if (was && was.consumed && resets === was.resets) continue;
            const changed = !!(was && resets && was.resets && resets > was.resets && was.resets <= now);
            if (changed && !was.consumed && w === "five_hour") events.push("reset");
            // a Codex banked reset spent early: the used % falls well below what the window had reached
            const early = agent === "codex" && !!(was && !changed && !was.consumed && was.used - used >= 10);
            if (early) events.push("reset");
            const fired = was && !changed && !early && was.fired;
            const crossed = !!(seen[key] && was && !changed && was.used < 100 && used >= 100 && !fired);
            if (crossed) events.push("limit");
            next[key] = { used: was && !changed && !early ? Math.max(was.used, used) : used, resets, fired: !!fired || crossed,
                          watched: resets > now || !!(was && !changed && was.watched), consumed: false };
            seen[key] = true;
        }
        observed = seen;
        saveQuotas(next);
        quotaNews(events);
    }
    // A limit reached: he is sad for a while. A limit back: he celebrates, once per reset.
    function quotaNews(events) {
        for (const event of events.filter((e, i) => events.indexOf(e) === i)) {
            const reset = event === "reset";
            command("react", reset ? "celebrate" : "sad");
            say("shell:limit", reset ? "done" : "error", reset ? t("bubble.reset", "✻ limit reset") : t("bubble.limit", "✗ usage limit reached"));
        }
    }
    function checkQuotaResets() {
        const next = Object.assign({}, quotas), events = [], now = Date.now() / 1000;
        for (const key of Object.keys(next)) {
            const q = next[key];
            if (!q.watched || q.consumed || q.resets > now) continue;
            next[key] = Object.assign({}, q, { used: 0, consumed: true });
            if (key.endsWith(":five_hour")) events.push("reset");
        }
        saveQuotas(next);
        quotaNews(events);
    }
    // One-shot deadline timer: armed for the next watched quota reset, and rearmed when they change.
    function nextQuotaDeadline() {
        let next = 0;
        for (const key of Object.keys(quotas || {})) {
            const q = quotas[key];
            if (!q || !q.watched || q.consumed) continue;
            const at = Number(q.resets);
            if (!Number.isFinite(at) || at <= 0) continue;
            const ms = at * 1000;
            if (ms <= Date.now()) return 1;
            if (!next || ms < next) next = ms;
        }
        return next;
    }
    function rearmQuotaTimer() {
        if (!enabled || instances <= 0) { quotaTimer.stop(); return; }
        const due = nextQuotaDeadline();
        if (!due) { quotaTimer.stop(); return; }
        quotaTimer.interval = Math.max(1, Math.min(2147483647, due - Date.now() + 20));
        quotaTimer.restart();
    }
    readonly property QtObject quotaTimer: Timer {
        repeat: false; running: false
        onTriggered: { clawd.checkQuotaResets(); clawd.rearmQuotaTimer(); }
    }
    onEnabledChanged: { if (!enabled) { sessions = ({}); bubble = null; } rearmQuotaTimer(); }
    onInstancesChanged: rearmQuotaTimer()
    onQuotasChanged: rearmQuotaTimer()
    // Codex keeps its limits in its own session logs: read them while a Codex session is running, and only then.
    readonly property bool codexLive: Object.values(sessions).some(s => s.agent === "codex" && !s.simulated)
    readonly property QtObject codexTimer: Timer {
        interval: 60000; repeat: true; triggeredOnStart: true
        running: clawd.enabled && clawd.instances > 0 && clawd.codexLive && !clawd.petAsleep && clawd.can("exec")
        onTriggered: clawd.plugin.exec(["python3", clawd.scripts + "/codex_limits.py"], (code, out) => { if (out) clawd.ingest(out); })
    }
    // Raise the terminal running that session: the first of its hook's ancestors that owns a window (Hyprland, Niri).
    function focus(key) {
        const s = sessions[key];
        if (!s || !s.pids || !s.pids.length || !can("exec") || !can("compositor")) return;
        const list = ({ hyprland: ["hyprctl", "clients", "-j"], niri: ["niri", "msg", "-j", "windows"] })[plugin.compositor.name];
        if (!list) return;
        plugin.exec(list, (code, out) => {
            let windows = [];
            try { windows = JSON.parse(out); } catch (error) { return; }
            if (!can("compositor")) return;
            for (const pid of s.pids) {
                const w = windows.find(w => w.pid === pid);
                if (!w) continue;
                const id = String(w.address || w.id).replace(/^0x/, "");
                const known = plugin.compositor.windows.find(k => String(k.id).replace(/^\w+:(0x)?/, "") === id);
                if (known) plugin.compositor.focusWindow(known.id);
                return;
            }
        });
    }
    // A new verb every ~30 s for each working session.
    function reroll() {
        const now = Date.now();
        let next = null;
        for (const [key, s] of Object.entries(sessions)) {
            let updated = null, subs = null;
            if (s.phase === "work" && now - (s.verbAt || 0) >= 30000) updated = Object.assign({}, s, { verb: pick(verbs), verbAt: now });
            for (const [id, sub] of Object.entries(s.subs || {})) if (sub.phase === "work" && now - (sub.verbAt || 0) >= 30000) {
                if (!subs) subs = Object.assign({}, s.subs);
                subs[id] = Object.assign({}, sub, { verb: pick(verbs), verbAt: now });
            }
            if (updated || subs) {
                next = next || Object.assign({}, sessions);
                if (updated && subs) updated.subs = subs;
                else if (subs) updated = Object.assign({}, s, { subs });
                next[key] = updated;
            }
        }
        if (next) sessions = next;
    }
    readonly property QtObject verbTimer: Timer { interval: 5000; repeat: true; running: clawd.enabled && clawd.thinking; onTriggered: clawd.reroll() }
    onPluginChanged: {
        if (plugin) { quotas = setting("quotas", {}) || {}; rearmQuotaTimer(); return; }
        sessions = ({}); bubble = null; effortPreview = null; quotaTimer.stop();
    }
    // A lower rank never replaces a higher one, unless the same key (that session moved on); shell bubbles (key "shell:...") fade sooner.
    function say(key, kind, text) {
        if (bubble && bubble.key !== key && !Mind.outranks(kind, bubble.kind)) return;
        bubble = { key, kind, text };
    }
    function dismiss(key, kind) {
        if (bubble && (key === undefined || bubble.key === key) && (kind === undefined || bubble.kind === kind)) bubble = null;
    }
    // Quiet sessions: an idle one goes; one at work (or waiting for a permission) stays until its Stop, its SessionEnd or the end
    // of its process, however long its build takes. 2 h without a process we can see (none known, or in a sandbox).
    function purge() {
        const now = Date.now(), next = {}, quiet = [];
        let changed = false;
        for (const [key, s] of Object.entries(sessions)) {
            if (s.simulated) { next[key] = s; continue; }
            if (now - s.last >= staleMs) {
                if (s.phase === "idle" || (!s.proc || s.hidden) && now - s.last >= 7200000) { changed = true; dismiss(key, "permission"); continue; }
                if (s.proc && !s.hidden) quiet.push(key);
            }
            const subs = Object.entries(s.subs || {}).filter(([, sub]) => sub.ended ? now - sub.ended < 30000 : now - sub.last < subMs);
            if (subs.length !== Object.keys(s.subs || {}).length) {
                next[key] = Object.assign({}, s, { subs: subs.reduce((o, [id, sub]) => Object.assign(o, { [id]: sub }), {}) });
                if (s.subOnly && !subs.some(([, sub]) => !sub.ended)) next[key].phase = "idle";
                changed = true;
            } else next[key] = s;
        }
        if (changed) sessions = next;
        if (quiet.length && now - checkedAt >= 30000 && can("exec")) { checkedAt = now; check(quiet); }
    }
    // Drops the quiet sessions whose process is gone: /proc/<pid>/stat is missing, or starts at another time (a reused pid).
    function check(keys) {
        const procs = keys.map(key => sessions[key].proc);
        plugin.exec(["sh", "-c", 'readlink /proc/self/ns/pid; cat "$@" 2>/dev/null; exit 0', "sh"].concat(procs.map(p => "/proc/" + p.split(":")[0] + "/stat")), (code, out) => {
            const lines = String(out || "").split("\n").filter(l => l), space = String(lines.shift() || "").replace(/\D/g, "");
            if (code !== 0 || !space) return;
            const live = lines.map(l => l.split(" ")[0] + ":" + l.slice(l.lastIndexOf(")") + 2).split(" ")[19] + ":" + space);
            const next = Object.assign({}, sessions);
            let changed = false;
            keys.forEach((key, i) => {
                const s = next[key];
                if (!s || s.proc !== procs[i] || Date.now() - s.last < staleMs || live.indexOf(procs[i]) >= 0) return;
                changed = true;
                if (procs[i].split(":")[2] !== space) { next[key] = Object.assign({}, s, { hidden: true }); return; }
                delete next[key];
                dismiss(key);
            });
            if (changed) sessions = next;
        });
    }
    readonly property QtObject purgeTimer: Timer {
        interval: Math.min(10000, clawd.staleMs / 4); repeat: true
        running: Object.keys(clawd.sessions).length > 0
        onTriggered: clawd.purge()
    }
    readonly property QtObject bubbleTimer: Timer { onTriggered: clawd.bubble = null }
    onBubbleChanged: {
        if (!bubble || bubble.kind === "permission") return bubbleTimer.stop();
        bubbleTimer.interval = String(bubble.key).startsWith("shell:") ? 4000 : 8000;
        bubbleTimer.restart();
    }

    function play(name) {
        if (!enabled) return "off";
        if (!manifest || ["throw", "toss"].indexOf(name) < 0 && Acts.NAMES.indexOf(name) < 0 && Sleep.NAMES.indexOf(name) < 0 && !Object.prototype.hasOwnProperty.call(manifest.animations, name)) return "unknown";
        command("play", name);
        return "ok";
    }

    function load(text) {
        try {
            const m = JSON.parse(text);
            if (m && m.frame && m.frame.w > 0 && m.frame.h > 0 && m.animations && typeof m.animations === "object") manifest = m;
            else console.warn("Clawd: invalid sprites/clawd.json");
        } catch (error) { console.warn("Clawd: bad sprites/clawd.json", error); }
    }

    readonly property QtObject manifestFile: FileView {
        path: decodeURIComponent(Qt.resolvedUrl("sprites/clawd.json").toString().replace("file://", ""))
        onLoaded: clawd.load(text())
        onLoadFailed: error => console.warn("Clawd: sprites/clawd.json not loaded", error)
    }
}
