import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.sdk

// Full-screen transparent surface; input reaches only Clawd and his menu, the rest of the desktop stays clickable.
PluginWindow {
    id: overlay
    property var pet: plugin && plugin.main ? plugin.main.pet : null
    readonly property var brain: plugin && plugin.main ? plugin.main.brain : null
    readonly property var here: screen ? pet.display(screen.name) : null
    readonly property bool menuHere: pet.menuOpen && Clawd.screenName === screen.name
    readonly property bool chatHere: pet.chatOpen && Clawd.chat && Clawd.screenName === screen.name
    readonly property bool journalHere: pet.journalOpen && Clawd.screenName === screen.name && !menuHere && !chatHere
    readonly property bool petHere: !!here && pet.width > 0 && pet.x < here.x + here.w && pet.x + pet.width > here.x
        && pet.y < here.y + here.h && pet.y + pet.height > here.y
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    // Hyprland's focus grab brings the keyboard and closes the panels on an outside click. Anywhere else (Sway...) an on-demand
    // surface gets no keyboard until it is clicked: the open panel takes it, and every screen's overlay catches the outside click.
    readonly property bool catching: !Clawd.hypr && (pet.menuOpen || pet.chatOpen && Clawd.chat)
    WlrLayershell.keyboardFocus: !menuHere && !chatHere ? WlrKeyboardFocus.None : Clawd.hypr ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive
    mask: Region {
        Region { item: hit.pressed || overlay.catching ? overlay.contentItem : hitBox.visible ? hitBox : null }
        Region { item: menu.visible ? menu : null }
        Region { item: bubble.visible ? bubble : null }
        Region { item: journal.visible ? journal : null }
        Region { item: chat.visible ? chat : null }
    }

    // frameBox = his whole frame, the anchor of everything around him; viewport = the part of it you see: minus what
    // pet.cover hides while he peeks from behind a window (a fake z-order: his layer is above every window).
    Item {
        id: frameBox
        // the press keeps its surface (Wayland implicit grab): stay mapped here while dragged onto another screen
        visible: (overlay.petHere || hit.pressed) && overlay.pet.mode !== "ko"
        x: overlay.here ? Math.round(overlay.pet.x - overlay.here.x) : 0
        y: overlay.here ? Math.round(overlay.pet.y - overlay.here.y) : 0
        width: body.implicitWidth
        height: body.implicitHeight
    }
    // Keep the grabber fixed to the screen. A MouseArea parented to Clawd moves
    // under the pointer as he is dragged across an otherwise empty desktop.
    MouseArea {
        id: hit
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        function at(mouse) {
            const p = mapToItem(null, mouse.x, mouse.y);
            return Qt.point(p.x + overlay.here.x, p.y + overlay.here.y);
        }
        onPressed: mouse => { const p = at(mouse); overlay.pet.press(mouse.button, p.x, p.y); }
        onPositionChanged: mouse => { const p = at(mouse); overlay.pet.move(p.x, p.y); }
        onReleased: mouse => { if (mouse.button === Qt.LeftButton) { const p = at(mouse); overlay.pet.release(p.x, p.y); } }
        onDoubleClicked: mouse => {
            if (mouse.button !== Qt.LeftButton) return;
            // Let MouseArea deliver the second press normally for a quick re-catch.
            if (overlay.pet.airborne() || (overlay.pet.mode === "drag" && overlay.pet.grab?.moved))
                mouse.accepted = false;
            else
                overlay.pet.doubleClick();
        }
        onCanceled: overlay.pet.release()
    }
    // While a panel is open without a focus grab: a click anywhere but on him or the panel closes it.
    MouseArea {
        anchors.fill: parent
        enabled: overlay.catching
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => {
            if (hitBox.visible && hitBox.contains(mapToItem(hitBox, mouse.x, mouse.y))) { mouse.accepted = false; return; }
            overlay.pet.menuOpen = false;
            overlay.pet.chatOpen = false;
        }
    }
    // The effort shift's show, behind him: a box around him, the whole screen for the shows with a charge (max and above).
    ShaderEffect {
        id: shiftFx
        readonly property bool big: !!overlay.shift && overlay.shift.bang > 0
        readonly property real cx: frameBox.x + frameBox.width / 2
        readonly property real cy: frameBox.y + frameBox.height / 2
        readonly property real radius: Math.max(frameBox.width, frameBox.height) / 2
        readonly property real half: overlay.shift ? radius * (2.6 + 9.5 * overlay.shift.power * overlay.shift.power) : 0
        visible: !!overlay.shift && overlay.shiftT >= 0 && frameBox.visible
        x: big ? 0 : Math.round(cx - half)
        y: big ? 0 : Math.round(cy - half)
        width: big ? overlay.width : Math.round(2 * half)
        height: big ? overlay.height : Math.round(2 * half)
        property size uSize: Qt.size(width, height)
        property point uOrigin: Qt.point(cx - x, cy - y)
        property color uColor: overlay.worn ? overlay.worn.color : "#D97757"
        property color uFrom: overlay.shiftFrom
        property real uTime: overlay.shiftT
        property real uPixel: Clawd.scale
        property real uSeed: overlay.shiftAt % 997 / 997
        property real uPower: overlay.shift ? overlay.shift.power : 0
        property real uSuper: overlay.shift && overlay.shift.super ? 1 : 0
        property real uTheme: overlay.shift ? overlay.shift.theme : 0
        property real uRadius: radius
        property real uBang: overlay.shift ? overlay.shift.bang : 0
        property real uReach: Math.min(overlay.height * 0.27, radius * 7)
        // the emblem stays whole on the screen when he stands on the floor or against an edge
        property point uAim: Qt.point(Math.max(uReach * 1.3, Math.min(width - uReach * 1.3, cx - x)), Math.max(uReach, Math.min(height - uReach, cy - y)))
        // the show is drawn on his pixel grid anyway: render one fragment per cell (16x fewer on a 4 px grid, the screen-wide
        // screen-wide shows above all), then scale the texture up unfiltered
        layer.enabled: visible
        layer.smooth: false
        layer.textureSize: Qt.size(Math.max(1, Math.ceil(width / Math.max(1, Clawd.scale))), Math.max(1, Math.ceil(height / Math.max(1, Clawd.scale))))
        fragmentShader: "shaders/shift.frag.qsb"
    }
    Item {
        id: viewport
        readonly property int hideL: Math.round(Math.max(0, Math.min(frameBox.width, overlay.pet.cut.l)))
        readonly property int hideR: Math.round(Math.max(0, Math.min(frameBox.width - hideL, overlay.pet.cut.r)))
        visible: frameBox.visible && width > 0
        x: frameBox.x + hideL
        y: frameBox.y
        width: frameBox.width - hideL - hideR
        height: frameBox.height
        clip: hideL > 0 || hideR > 0
        // a throw tilts or tumbles him in the air (ClawdPet.spin); upright again on landing, the short way round
        rotation: overlay.pet.spin
        Behavior on rotation {
            enabled: overlay.pet.mode !== "fall"
            RotationAnimation { duration: 140; direction: RotationAnimation.Shortest; easing.type: Easing.OutCubic }
        }
        // caught in mid-air (pet.caught): the hand stops him at the top, his body stretches on with the speed he had, then snaps back
        transform: [
            Scale { id: catchStretch; origin.x: viewport.width / 2; origin.y: 0 },
            Scale { id: shiftPop; origin.x: viewport.width / 2; origin.y: viewport.height },   // the effort shift's squash and stretch
            Translate { x: overlay.shiftShake }
        ]
        // the effort shift: a squash, a stretch, an elastic settle, all bigger the higher the effort
        SequentialAnimation {
            id: shiftPopAnim
            property real p: 0
            ParallelAnimation {
                NumberAnimation { target: shiftPop; property: "yScale"; to: 1 - 0.04 - 0.08 * shiftPopAnim.p; duration: 70; easing.type: Easing.OutQuad }
                NumberAnimation { target: shiftPop; property: "xScale"; to: 1 + 0.04 + 0.08 * shiftPopAnim.p; duration: 70; easing.type: Easing.OutQuad }
            }
            ParallelAnimation {
                NumberAnimation { target: shiftPop; property: "yScale"; to: 1 + 0.06 + 0.2 * shiftPopAnim.p; duration: 90; easing.type: Easing.OutQuad }
                NumberAnimation { target: shiftPop; property: "xScale"; to: 1 - 0.04 - 0.1 * shiftPopAnim.p; duration: 90; easing.type: Easing.OutQuad }
            }
            ParallelAnimation {
                NumberAnimation { target: shiftPop; property: "yScale"; to: 1; duration: 300 + 400 * shiftPopAnim.p; easing.type: Easing.OutElastic; easing.amplitude: 1.2; easing.period: 0.3 }
                NumberAnimation { target: shiftPop; property: "xScale"; to: 1; duration: 300 + 400 * shiftPopAnim.p; easing.type: Easing.OutElastic; easing.amplitude: 1.2; easing.period: 0.3 }
            }
        }
        // max and above: he crouches while he charges (until the detonation at shift.bang), then is flung tall and wobbles back
        SequentialAnimation {
            id: shiftSuperAnim
            property real kick: 1
            property int charge: 900
            ParallelAnimation {
                NumberAnimation { target: shiftPop; property: "yScale"; to: 1 - 0.22 * shiftSuperAnim.kick; duration: shiftSuperAnim.charge; easing.type: Easing.InQuad }
                NumberAnimation { target: shiftPop; property: "xScale"; to: 1 + 0.18 * shiftSuperAnim.kick; duration: shiftSuperAnim.charge; easing.type: Easing.InQuad }
            }
            ParallelAnimation {
                NumberAnimation { target: shiftPop; property: "yScale"; to: 1 + 0.45 * shiftSuperAnim.kick; duration: 80; easing.type: Easing.OutQuad }
                NumberAnimation { target: shiftPop; property: "xScale"; to: 1 - 0.2 * shiftSuperAnim.kick; duration: 80; easing.type: Easing.OutQuad }
            }
            ParallelAnimation {
                NumberAnimation { target: shiftPop; property: "yScale"; to: 1; duration: 1100; easing.type: Easing.OutElastic; easing.amplitude: 1.4; easing.period: 0.25 }
                NumberAnimation { target: shiftPop; property: "xScale"; to: 1; duration: 1100; easing.type: Easing.OutElastic; easing.amplitude: 1.4; easing.period: 0.25 }
            }
        }
        SequentialAnimation {
            id: catchPop
            property real power: 0
            ParallelAnimation {
                NumberAnimation { target: catchStretch; property: "yScale"; to: 1 + 0.12 + 0.2 * catchPop.power; duration: 60; easing.type: Easing.OutQuad }
                NumberAnimation { target: catchStretch; property: "xScale"; to: 1 - 0.08 - 0.1 * catchPop.power; duration: 60; easing.type: Easing.OutQuad }
            }
            ParallelAnimation {
                NumberAnimation { target: catchStretch; property: "yScale"; to: 1; duration: 320; easing.type: Easing.OutElastic; easing.amplitude: 1.2; easing.period: 0.35 }
                NumberAnimation { target: catchStretch; property: "xScale"; to: 1; duration: 320; easing.type: Easing.OutElastic; easing.amplitude: 1.2; easing.period: 0.35 }
            }
        }
        Connections {
            target: overlay.pet
            function onCaught(power) {
                if (Clawd.lowMotion) return;
                catchPop.stop();
                catchPop.power = power;
                catchPop.start();
            }
        }

            ClawdSprite {
                id: body
                x: -viewport.hideL
                width: implicitWidth
                height: implicitHeight
                animation: overlay.pet.animation
                mirrored: overlay.pet.mirrored
                reverse: overlay.pet.reverse
                running: false
                frame: overlay.pet.frame
                // the effort colour: only his body pixels are recoloured (shaders/tint.frag), so every animation carries it
                readonly property var tint: Clawd.displayedEffortStyle
                layer.enabled: !!tint
                layer.smooth: false
                layer.effect: ShaderEffect {
                    property color uColor: body.tint ? body.tint.color : "#D97757"
                    property real uMode: body.tint && !Clawd.lowMotion ? body.tint.mode : 0
                    property real uTime: overlay.tintTime
                    property size uGrid: body.size ? Qt.size(body.size.w, body.size.h) : Qt.size(1, 1)
                    property color uFrom: overlay.shiftFrom
                    property real uShift: overlay.shiftWash
                    property real uPower: overlay.shift ? (overlay.shift.bang > 0 ? 2 : overlay.shift.power) : 0
                    fragmentShader: "shaders/tint.frag.qsb"
                }
            }

        // On his head: the catboy's ears, the Santa hat at Christmas, or both (the ears poke out under the hat), each placed on the
        // frame's hat anchor (clawd.json).
        Loader {
            id: accessory
            active: (Clawd.catboy || Clawd.christmas) && viewport.visible && body.visible
            sourceComponent: Image {
                readonly property var head: body.clip?.hat?.[body.displayFrame]
                readonly property bool hat: Clawd.christmas
                visible: body.visible && head != null
                x: head ? body.x + Math.round((body.mirrored ? body.size.w - head[0] : head[0]) * body.pixelScale - width / 2) : 0
                y: head ? Math.round((head[1] - (hat ? 7 : 4)) * body.pixelScale) : 0
                width: Math.round(sourceSize.width * body.pixelScale)
                height: Math.round(sourceSize.height * body.pixelScale)
                source: !hat ? "sprites/catboy.png" : Clawd.catboy ? "sprites/christmas-catboy.png" : "sprites/christmas-hat.png"
                smooth: false
                mirror: body.mirrored
                Accessible.ignored: true
            }
        }
    }

    // The effort shift: each time he changes into a look, a show around him (shaders/shift.frag) and over him (the wash
    // in tint.frag, the squash and stretch above), bigger the higher the effort; max and above charge then detonate
    // (js/effort.mjs shift()). Back to his own orange, or the same look again after a pause between two turns, no show.
    property var shift: null
    property real shiftAt: 0
    property real shiftT: -1
    property color shiftFrom: "#D97757"
    property var worn: null
    property var lastWorn: null
    property real lastWornAt: 0
    readonly property real shiftWash: shift && shiftT >= 0 ? Math.max(0, Math.min(1, (shiftT - shift.wipeFrom) / (shift.wipeTo - shift.wipeFrom))) : 1
    // max and above: he trembles harder and harder while charging, a jolt at the blast
    readonly property real shiftShake: !shift || !shift.bang || shiftT < 0 ? 0
        : shiftT < shift.bang ? Math.round(Math.sin(shiftT * 95) * Clawd.scale * 1.2 * shift.kick * shiftT / shift.bang)
        : Math.round(Math.sin(shiftT * 70) * Clawd.scale * 2 * shift.kick * Math.max(0, 1 - (shiftT - shift.bang) / 0.4))
    function lookChanged() {
        const st = Clawd.displayedEffortStyle;
        const prev = worn;
        const same = (a, b) => !!a && !!b && a.mode === b.mode && String(a.color) === String(b.color);
        if (same(st, prev) || (!st && !prev)) return;
        worn = st;
        const now = Date.now();
        if (!st) { lastWorn = prev; lastWornAt = now; return; }
        if (!prev && !Clawd.effortPreview && same(st, lastWorn) && now - lastWornAt < 20000) return;
        if (Clawd.lowMotion || !viewport.visible) return;
        const sh = Clawd.effortShift(st);
        if (!sh) return;
        shiftFrom = prev ? prev.color : "#D97757";
        shift = sh;
        shiftAt = now;
        shiftT = 0;
        shiftPopAnim.stop();
        shiftSuperAnim.stop();
        if (sh.bang) { shiftSuperAnim.kick = sh.kick; shiftSuperAnim.charge = sh.bang * 1000; shiftSuperAnim.start(); }
        else { shiftPopAnim.p = sh.power; shiftPopAnim.start(); }
    }
    Connections { target: Clawd; function onDisplayedEffortStyleChanged() { overlay.lookChanged(); } }
    FrameAnimation {
        running: overlay.shiftT >= 0
        onTriggered: {
            const t = (Date.now() - overlay.shiftAt) / 1000;
            if (!overlay.shift || t > overlay.shift.life) { overlay.shiftT = -1; overlay.shift = null; }
            else if (t - overlay.shiftT >= 0.033 || overlay.shiftT < 0) overlay.shiftT = t;
        }
    }

    // The effort clock (seconds) and the sparks around him for the electric, gold, space and infinity looks.
    property real tintTime: 0
    FrameAnimation { running: !!Clawd.displayedEffortStyle && Clawd.displayedEffortStyle.mode > 0 && !Clawd.lowMotion && viewport.visible; onTriggered: {
        // pixel art does not need 60 images a second: the particle looks (mode 3+) are redrawn 30 times a second at most
        const now = (Date.now() / 1000) % 4096;
        if (Clawd.displayedEffortStyle.mode < 3 || Math.abs(now - overlay.tintTime) >= 0.033 || now < overlay.tintTime) overlay.tintTime = now;
    } }
    // What floats around him at the top efforts (electric, gold, space, infinity): shaders/aura.frag over his sprite grown by
    // a margin, wider for infinity (its halo floats over his head, its signs rise at his sides).
    ShaderEffect {
        id: aura
        readonly property real ps: body.pixelScale
        readonly property int pad: Clawd.displayedEffortStyle && Clawd.displayedEffortStyle.mode === 6 ? 8 : 4
        visible: viewport.visible && !Clawd.lowMotion && !!Clawd.displayedEffortStyle && !!Clawd.displayedEffortStyle && Clawd.displayedEffortStyle.mode >= 3
        x: frameBox.x - pad * ps; y: frameBox.y - pad * ps
        width: frameBox.width + 2 * pad * ps; height: frameBox.height + 2 * pad * ps
        property color uColor: Clawd.displayedEffortStyle ? Clawd.displayedEffortStyle.color : "#ffffff"
        property real uMode: Clawd.displayedEffortStyle ? Clawd.displayedEffortStyle.mode : 0
        property real uTime: overlay.tintTime
        property size uGrid: Qt.size(width / ps, height / ps)
        property vector4d uBody: Qt.vector4d(pad, pad, body.size ? body.size.w : 1, body.size ? body.size.h : 1)
        // drawn once per cell of his pixel grid into a small texture, then scaled up unfiltered: ps * ps times fewer fragments
        layer.enabled: visible
        layer.smooth: false
        layer.textureSize: Qt.size(Math.max(1, Math.round(width / ps)), Math.max(1, Math.round(height / ps)))
        fragmentShader: "shaders/aura.frag.qsb"
    }

    // The petting hand: a strip over Clawd, frame-locked to his petpet strips (same frame count, sprites.py).
    Image {
        readonly property var strip: Clawd.manifest && Clawd.manifest.hand || null
        visible: !!strip && viewport.visible && overlay.pet.animation.startsWith("petpet")
        x: frameBox.x - 3 * Clawd.scale
        y: frameBox.y - 6 * Clawd.scale
        width: 16 * Clawd.scale
        height: strip ? Math.round(width * strip.h / strip.w) : 0
        source: strip ? Qt.resolvedUrl("sprites/" + strip.file) : ""
        sourceClipRect: strip ? Qt.rect(overlay.pet.frame % strip.frames * strip.w, 0, strip.w, strip.h) : Qt.rect(0, 0, 0, 0)
        smooth: false
    }

    // A throw's smoke and dust (pet.puffs, global px) and the blast KO off a screen edge (pet.smash): click-through, both
    // timed by fxNow, which only runs while something is still fading. Only the screen under the effects drives it.
    property real fxNow: Date.now()
    function puffsHere() {
        const h = overlay.here, ps = overlay.pet ? overlay.pet.puffs : null;
        if (!h || !ps || !ps.length) return [];
        return ps.filter(p => p.x >= h.x - 256 && p.x <= h.x + h.w + 256 && p.y >= h.y - 256 && p.y <= h.y + h.h + 256);
    }
    readonly property var puffList: puffsHere()
    FrameAnimation {
        id: fx
        onTriggered: {
            overlay.fxNow = Date.now();
            const p = overlay.puffList, last = p.length ? p[p.length - 1].t : 0;
            if (overlay.fxNow - last > overlay.pet.puffLife && (!overlay.smashHere || overlay.smashStart && overlay.fxNow - overlay.smashStart > smashFx.life)) stop();
        }
    }
    Connections {
        target: overlay.pet
        function onPuffsChanged() {
            if (!overlay.puffsHere().length) return;
            overlay.fxNow = Date.now();
            fx.start();
        }
        function onSmashChanged() {
            const s = overlay.pet.smash;
            overlay.smashStart = 0;
            smashShot.armed = false;
            smashShot.caught = false;
            if (!s || !overlay.here || s.display !== overlay.screen.name) { smashArm.stop(); smashGo.stop(); return; }
            overlay.fxNow = Date.now();
            fx.start();
            if (Clawd.lowMotion) overlay.smashStart = Date.now();
            else { smashArm.restart(); smashGo.restart(); }
        }
    }

    // The blast KO, fighting-game style: a hit freeze while the screen is captured (without him), then the blast with the
    // camera shaking and punching in: the frozen capture shakes in place of the desktop for shakeLife s.
    readonly property bool smashHere: !!pet.smash && !!here && pet.smash.display === screen.name
    property real smashStart: 0         // ms, once the capture is in (or it gave up); 0 = still freezing
    readonly property real smashT: smashHere && smashStart ? Math.max(0, (fxNow - smashStart) / 1000) : -1
    readonly property real shakeLife: pet.smash?.look?.shake ?? 0.45
    readonly property real shakeAmp: smashT >= 0 && smashT < shakeLife && !Clawd.lowMotion ? 15 * Math.pow(1 - smashT / shakeLife, 2) : 0
    readonly property point shake: Qt.point(Math.round(shakeAmp * Math.sin(smashT * 97)), Math.round(shakeAmp * 0.75 * Math.sin(smashT * 73 + 1.3)))
    Timer { id: smashArm; interval: 34; onTriggered: smashShot.armed = true }   // his last frame off the screen first
    Timer { id: smashGo; interval: 160; onTriggered: if (overlay.smashHere && !overlay.smashStart) overlay.smashStart = Date.now() }
    Loader {
        id: smashShot
        property bool armed: false
        property bool caught: false     // in before the blast started: a capture arriving later would pop in mid-shake
        readonly property bool shown: caught && overlay.shakeAmp > 0
        active: armed && overlay.smashHere && overlay.smashT < overlay.shakeLife
        visible: shown
        x: overlay.shake.x; y: overlay.shake.y
        width: overlay.width; height: overlay.height
        scale: 1 + 2.4 * overlay.shakeAmp / Math.max(1, Math.min(width, height))   // the punch-in also hides the edges
        sourceComponent: ScreencopyView {
            anchors.fill: parent
            captureSource: overlay.screen
            live: false
            paintCursor: false
            onHasContentChanged: if (hasContent && overlay.smashHere && !overlay.smashStart) { smashShot.caught = true; overlay.smashStart = Date.now(); }
        }
    }

    Repeater {
        model: overlay.puffList
        Rectangle {
            required property var modelData
            readonly property real age: Math.max(0, (overlay.fxNow - modelData.t) / overlay.pet.puffLife)
            readonly property real px: Math.max(1, Math.round(modelData.s * Clawd.scale * (1 + age * 1.2)))
            visible: age < 1 && !smashShot.shown   // the capture holds them meanwhile
            x: Math.round(modelData.x - overlay.here.x + modelData.dx * age * 0.65 - px / 2)
            y: Math.round(modelData.y - overlay.here.y + modelData.dy * age * 0.65 - px / 2)
            width: px; height: px
            color: age < 0.25 ? "#f4f1ec" : age < 0.6 ? "#d9d4cc" : "#b9b2a8"
            opacity: 0.75 * (1 - age)
        }
    }
    // The blast is shaded once per cell of his pixel grid (the shader snaps every pixel to it anyway), not once per screen
    // pixel: smashFx is laid out on whole cells and smashTex keeps one texel per cell, shown unsmoothed. Same picture,
    // pixel times fewer fragments.
    readonly property int smashCols: Math.ceil(overlay.width / Clawd.scale)
    readonly property int smashRows: Math.ceil(overlay.height / Clawd.scale)
    ClawdSmash {
        id: smashFx
        reducedMotion: Clawd.lowMotion
        width: overlay.smashCols * Clawd.scale; height: overlay.smashRows * Clawd.scale
        readonly property var s: overlay.smashHere ? overlay.pet.smash : null
        t: overlay.smashT
        ox: s ? s.x - overlay.here.x : 0
        oy: s ? s.y - overlay.here.y : 0
        angle: s ? s.angle : 0
        seed: s ? s.at % 997 / 997 : 0
        power: s ? s.power : 0
        pixel: Clawd.scale
        look: s ? s.look : null
    }
    ShaderEffectSource {
        id: smashTex
        sourceItem: smashFx
        hideSource: true
        live: smashFx.visible
        smooth: false
        textureSize: Qt.size(overlay.smashCols, overlay.smashRows)
        visible: smashFx.visible
        x: overlay.shake.x; y: overlay.shake.y
        width: smashFx.width; height: smashFx.height
    }

    // Region tracks only its item's own geometry, never a moving parent's, so mirror the viewport here.
    // Allow a late click along the last ~85 ms of flight. Cap the extra
    // reach so a fast throw doesn't intercept clicks far across the desktop.
    readonly property int catchPad: pet.airborne() ? Math.max(36, Math.round(Math.max(viewport.width, viewport.height) * 0.6)) : 0
    Item {
        id: hitBox
        readonly property int pad: overlay.catchPad
        readonly property int trailX: pad ? Math.round(Math.max(-120, Math.min(120, (overlay.pet.mode === "hop" ? overlay.pet.vx : overlay.pet.throwVx) * 0.085))) : 0
        readonly property int trailY: pad ? Math.round(Math.max(-120, Math.min(120, overlay.pet.vy * 0.085))) : 0
        x: viewport.x - pad - Math.max(0, trailX)
        y: viewport.y - pad - Math.max(0, trailY)
        width: viewport.width + 2 * pad + Math.abs(trailX)
        height: viewport.height + 2 * pad + Math.abs(trailY)
        visible: viewport.visible
    }

    Item {
        id: speechAnchor
        x: frameBox.x
        y: frameBox.y + (accessory.status === Loader.Ready && accessory.item?.visible ? Math.min(0, accessory.item.y) : 0)
        width: frameBox.width
        height: frameBox.height
    }

    ClawdBubble {
        id: bubble
        anchor: speechAnchor
        visible: !!Clawd.bubble && overlay.petHere && !overlay.menuHere && !overlay.journalHere
    }

    // Above his head while an agent works, or what he mumbles in his sleep; deliberately not in the mask: clicks go through it.
    ClawdThought {
        id: thought
        anchor: speechAnchor
        say: overlay.pet.mumble
        visible: (Clawd.thinking || !!overlay.pet.mumble && Clawd.thoughts !== "off") && overlay.petHere && !bubble.visible && !overlay.menuHere && !overlay.journalHere
    }

    ClawdJournal {
        id: journal
        pet: overlay.pet
        anchor: frameBox
        visible: overlay.journalHere
    }

    // Several agents busy at once: how many, beside his head.
    Text {
        visible: frameBox.visible && Clawd.busyCount >= 2
        x: frameBox.x + frameBox.width - width
        y: frameBox.y + 2 * Clawd.scale - height / 2
        text: "[" + Clawd.busyCount + "]"
        color: Clawd.theme.peach
        font.family: Clawd.theme.fontFamily; font.pixelSize: Math.round(Clawd.s(12)); font.bold: true
    }

    ClawdChat {
        id: chat
        pet: overlay.pet
        brain: overlay.brain
        anchor: frameBox
        visible: overlay.chatHere
    }

    ClawdMenu {
        id: menu
        pet: overlay.pet
        anchor: frameBox
        visible: overlay.menuHere
    }

    HyprlandFocusGrab { windows: [overlay]; active: Clawd.hypr && (overlay.menuHere || overlay.chatHere); onCleared: { overlay.pet.menuOpen = false; overlay.pet.chatOpen = false; } }
    Component.onCompleted: Clawd.mounted()
    Component.onDestruction: Clawd.unmounted()
}
