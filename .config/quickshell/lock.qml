// KOX OS lockscreen — real session lock (WlSessionLock + PAM).
//
// Choreography (all on-demand, no resident daemon):
//   1. kox-lock (Super+Ctrl+L) spawns this file.
//   2. A fullscreen "veil" layer overlay fades the desktop to dark
//      (QML-driven opacity) while the engine warms up — the keypress
//      reads as a fluid dim, not a hard cut.
//   3. ~330 ms in, the session lock engages; the compositor blanks the
//      near-black screen for the frame or two the lock surface needs,
//      and the veil is retired shortly after the surface presents.
//   4. The clock blooms in first, then the date, then the password pill
//      (staged settle: fade + rise + a 0.97 -> 1.0 scale, ~390 ms total).
//   5. Correct password: the UI collapses (~150 ms, reverse of the
//      entrance), the lock releases, then the process quits. Strict
//      order: locked=false BEFORE Qt.quit() — quitting while locked
//      would make the compositor kill the session.
//
// Focus: the password field force-grabs active focus on surface creation
// (plus timed retries and click-anywhere refocus) — no click needed to
// start typing.
//
// The lockscreen UI lives in ONE Component shared by the session-lock
// surface and the dry-run check window, so test and production paths
// cannot drift and delegate-path bugs surface during dry-runs.
//
// Test hook: KOX_LOCK_DRY=1 loads the file without mapping the veil or
// engaging the lock, and renders the exact surface content in a plain
// check window instead.
//
// PAM policy: ~/.config/quickshell/pam/lock.conf (user-owned,
// auth required pam_unix.so).
//
//   quickshell -p ~/.config/quickshell/lock.qml
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam

Scope {
    id: root

    readonly property bool dryRun: Quickshell.env("KOX_LOCK_DRY") === "1"
    property color accentColor: "#ff79c6"

    function readAccent(css) {
        const match = /@define-color\s+accent_color\s+(#[0-9a-fA-F]{6,8})\s*;/.exec(css)
        if (match)
            root.accentColor = match[1]
    }

    FileView {
        id: accentFile
        path: Quickshell.env("HOME") + "/.config/waybar/theme-accent.css"
        watchChanges: true
        onLoaded: root.readAccent(this.text())
        onFileChanged: this.reload()
    }

    signal unlocked()
    signal failed()

    // ── shared auth state (every monitor surface binds to these) ──
    property string currentText: ""
    property bool unlockInProgress: false
    property bool showFailure: false
    property real failFlash: 0
    // shake + entrance are shared properties so animations never
    // reference ids inside per-screen surfaces.
    property real shakeX: 0
    property real uiClock: 0
    property real uiDate: 0
    property real uiPill: 0
    property real uiSettleScale: 0.97

    // ── veil choreography state ──
    property bool veilUp: false
    property real veilOpacity: 0

    onCurrentTextChanged: showFailure = false

    function tryUnlock() {
        if (currentText === "" || unlockInProgress)
            return
        unlockInProgress = true
        pam.start()
    }

    PamContext {
        id: pam
        configDirectory: "pam"
        config: "lock.conf"
        // pam_unix asks for the password as an echo-off prompt.
        onPamMessage: {
            if (this.responseRequired)
                this.respond(root.currentText)
        }
        onCompleted: result => {
            root.unlockInProgress = false
            if (result == PamResult.Success) {
                root.unlocked()
            } else {
                root.currentText = ""
                root.failed()
            }
        }
    }

    Component.onCompleted: {
        root.veilUp = true
        veilFx.restart()
        engageTimer.restart()
    }
    onUnlocked: {
        console.log("KOX-LOCK: PAM SUCCESS - unlocking the session")
        exitFx.restart()
    }
    onFailed: {
        showFailure = true
        console.log("KOX-LOCK: PAM failed - clearing entry")
        failFx.restart()
    }

    // ── pre-lock veil: fullscreen dim overlay (single screen) ──
    // Keyboard-grabbing so muscle-memory typing during the handover is
    // swallowed instead of leaking into the focused app.
    PanelWindow {
        id: veil
        visible: root.veilUp && !root.dryRun
        color: "transparent"
        aboveWindows: true
        focusable: true
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }

        Rectangle {
            anchors.fill: parent
            color: "#f2191b20"
            opacity: root.veilOpacity
        }
    }

    NumberAnimation {
        id: veilFx
        target: root
        property: "veilOpacity"
        to: 1
        duration: 200
        easing.type: Easing.OutCubic
    }

    // A lock surface can only be created on a real output; never engage
    // before the compositor has at least one valid screen (CachyOS race).
    function hasRealScreen() {
        const screens = Quickshell.screens
        return screens !== null && screens !== undefined && screens.length > 0
    }

    // engage the session lock once the veil has covered the screen
    Timer {
        id: engageTimer
        interval: 220
        // wait for a valid screen instead of aborting lock surface creation;
        // retry (not exit) if the surface can't be created yet.
        onTriggered: {
            if (root.dryRun)
                return
            if (!root.hasRealScreen()) {
                engageTimer.restart()
                return
            }
            lock.locked = true
        }
    }

    // ── entrance: clock settles, then date, then pill (staged bloom) ──
    // Total 390 ms: confident, not slow. The 0.97 -> 1.0 settle from
    // efb1845 is kept and given the longest, softest tail.
    SequentialAnimation {
        id: enterFx
        ParallelAnimation {
            NumberAnimation { target: root; property: "uiClock"; to: 1; duration: 260; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "uiSettleScale"; from: 0.97; to: 1.0; duration: 320; easing.type: Easing.OutCubic }
            SequentialAnimation {
                PauseAnimation { duration: 90 }
                NumberAnimation { target: root; property: "uiDate"; to: 1; duration: 220; easing.type: Easing.OutCubic }
            }
            SequentialAnimation {
                PauseAnimation { duration: 170 }
                NumberAnimation { target: root; property: "uiPill"; to: 1; duration: 220; easing.type: Easing.OutCubic }
            }
        }
    }

    // ── exit: collapse the UI (reverse of entrance), then release the
    // lock and quit. Pill leaves first, clock last, 150 ms total. ──
    SequentialAnimation {
        id: exitFx
        ParallelAnimation {
            NumberAnimation { target: root; property: "uiPill"; to: 0; duration: 90; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "uiDate"; to: 0; duration: 110; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "uiClock"; to: 0; duration: 150; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "uiSettleScale"; to: 0.985; duration: 150; easing.type: Easing.OutCubic }
        }
        ScriptAction {
            script: {
                // strict order: release the session lock first, then quit.
                lock.locked = false
                Qt.quit()
            }
        }
    }

    ParallelAnimation {
        id: failFx
        // red flash on the pill border: quick rise, calm fade
        SequentialAnimation {
            NumberAnimation { target: root; property: "failFlash"; to: 1; duration: 60 }
            NumberAnimation { target: root; property: "failFlash"; to: 0; duration: 460; easing.type: Easing.OutCubic }
        }
        // horizontal shake, decaying amplitude
        SequentialAnimation {
            NumberAnimation { target: root; property: "shakeX"; to: -8; duration: 45; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "shakeX"; to: 7; duration: 45; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "shakeX"; to: -5; duration: 45; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "shakeX"; to: 3; duration: 45; easing.type: Easing.OutQuad }
            NumberAnimation { target: root; property: "shakeX"; to: 0; duration: 45; easing.type: Easing.OutQuad }
        }
    }

    // ── the lockscreen UI: one definition, two consumers ──
    // Instantiated inside every WlSessionLockSurface (per monitor) and in
    // the dry-run check window. Bindings and animations target shared
    // root properties only — no cross-surface id references.
    Component {
        id: lockUi

        Rectangle {
            anchors.fill: parent
            color: "#f2191b20"

            // ── background depth: near-black base + a faint layered
            // accent halo behind the content. Plain Rectangles and
            // opacity only — no blur, no shader, no image.
            Rectangle {
                anchors.centerIn: parent
                width: 760
                height: 760
                radius: 380
                color: root.accentColor
                opacity: 0.010 * root.uiClock
            }
            Rectangle {
                anchors.centerIn: parent
                width: 520
                height: 520
                radius: 260
                color: root.accentColor
                opacity: 0.014 * root.uiClock
            }
            Rectangle {
                anchors.centerIn: parent
                width: 300
                height: 300
                radius: 150
                color: root.accentColor
                opacity: 0.016 * root.uiClock
            }

            Component.onCompleted: {
                enterFx.restart()
                veilClose.restart()
            }

            // retire the veil a beat after the surface presents
            Timer {
                id: veilClose
                interval: 90
                onTriggered: root.veilUp = false
            }

            // keyboard focus: grab on creation + timed retries so the
            // password field is ready to type without any click.
            Timer { interval: 120; running: true; onTriggered: field.forceActiveFocus() }
            Timer { interval: 420; running: true; onTriggered: field.forceActiveFocus() }

            // click anywhere -> back to the password field
            MouseArea {
                anchors.fill: parent
                onClicked: field.forceActiveFocus()
            }

            Column {
                id: content
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -14
                spacing: 0
                transform: Scale {
                    origin.x: content.width / 2
                    origin.y: content.height / 2
                    xScale: root.uiSettleScale
                    yScale: root.uiSettleScale
                }

                // ── clock: the hero. Nothing's Ndot 57 dot-matrix face,
                // hours full white, minutes held back, colon in accent.
                Text {
                    id: clock
                    anchors.horizontalCenter: parent.horizontalCenter
                    textFormat: Text.RichText
                    // Ndot 57 is installed user-level (~/.local/share/fonts/ndot)
                    // and is NEVER committed to the repo.
                    font.family: "Ndot 57"
                    opacity: root.uiClock
                    transform: Translate { y: (1 - root.uiClock) * 18 }
                    property var now: new Date()
                    text: "<span style=\"font-size:176px; color:#f4f4f0\">"
                          + Qt.formatDateTime(now, "HH")
                          + "</span><span style=\"font-size:176px; color:" + root.accentColor + "\">:</span>"
                          + "<span style=\"font-size:176px; color:rgba(244,244,240,0.50)\">"
                          + Qt.formatDateTime(now, "mm") + "</span>"
                    Timer {
                        interval: 1000
                        running: true
                        repeat: true
                        onTriggered: clock.now = new Date()
                    }
                }

                // breathing room under the clock's tall dot-matrix line
                Item { width: 1; height: 6 }

                // ── date line: accent dot + spaced caps ──
                Item {
                    width: dateText.implicitWidth + 14
                    height: dateText.implicitHeight
                    anchors.horizontalCenter: parent.horizontalCenter
                    opacity: root.uiDate
                    transform: Translate { y: (1 - root.uiDate) * 10 }

                    Rectangle {
                        width: 4
                        height: 4
                        radius: 2
                        color: root.accentColor
                        opacity: 0.9
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        id: dateText
                        anchors.right: parent.right
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12
                        font.letterSpacing: 3.2
                        color: Qt.rgba(0.957, 0.957, 0.941, 0.52)
                        text: Qt.formatDateTime(clock.now, "dddd · MMMM d").toString().toUpperCase()
                    }
                }

                Item { width: 1; height: 30 }

                // ── password pill: understated field, accent focus ring ──
                Item {
                    id: pillWrap
                    width: pillRow.width + 48
                    height: 52
                    anchors.horizontalCenter: parent.horizontalCenter
                    opacity: root.uiPill
                    transform: Translate { x: root.shakeX; y: (1 - root.uiPill) * 12 }

                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: field.activeFocus ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.055)
                                                 : Qt.rgba(1, 1, 1, 0.035)
                        border.width: 1
                        border.color: field.activeFocus ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.55)
                                                        : Qt.rgba(1, 1, 1, 0.10)
                        Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }
                    // outer focus ring: a quiet second beat around the pill
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -4
                        radius: 16
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
                        opacity: field.activeFocus ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                    // failure flash overlay (opacity animated by failFx)
                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: "transparent"
                        border.color: "#ff6b6b"
                        border.width: 1.2
                        opacity: root.failFlash
                    }

                    Row {
                        id: pillRow
                        anchors.centerIn: parent
                        spacing: 12

                        Text {
                            text: "\uF023"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 15
                            color: root.unlockInProgress ? Qt.rgba(1, 1, 1, 0.28)
                                                         : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.85)
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        TextField {
                            id: field
                            width: 218
                            enabled: !root.unlockInProgress
                            focus: true
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 16
                            font.letterSpacing: 1
                            color: "#f4f4f0"
                            echoMode: TextInput.Password
                            placeholderText: "password"
                            placeholderTextColor: Qt.rgba(1, 1, 1, 0.22)
                            selectionColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.30)
                            selectedTextColor: "#ffffff"
                            background: Rectangle { color: "transparent" }
                            anchors.verticalCenter: parent.verticalCenter
                            onTextChanged: root.currentText = this.text
                            onAccepted: root.tryUnlock()
                        }
                    }
                }

                Item { width: 1; height: 12 }

                // ── status line: verifying / failure ──
                // Always laid out (fixed height) so feedback never shifts
                // the composition; only its opacity changes.
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 16
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 11
                    font.letterSpacing: 2.4
                    color: root.showFailure ? Qt.rgba(1, 0.42, 0.42, 0.9) : Qt.rgba(1, 1, 1, 0.42)
                    opacity: (root.unlockInProgress || root.showFailure) ? root.uiPill : 0
                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    text: root.unlockInProgress ? "VERIFYING" : "INCORRECT PASSWORD"
                }
            }
        }
    }

    WlSessionLock {
        id: lock
        // engaged by engageTimer once the veil has faded over the desktop
        locked: false

        // One surface per connected monitor, created automatically.
        WlSessionLockSurface {
            id: lockSurface
            color: "transparent"
            Loader {
                anchors.fill: parent
                sourceComponent: lockUi
            }
        }
    }

    // ── dry-run check window: renders the exact surface content in a
    // plain window so delegate-path bugs surface during testing without
    // ever touching the real session. Never maps on a real lock. ──
    Window {
        visible: root.dryRun
        title: "KOX lock check"
        width: 1024
        height: 720
        color: "#f2191b20"
        flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint

        Loader {
            anchors.fill: parent
            active: root.dryRun
            sourceComponent: lockUi
        }
    }
}
