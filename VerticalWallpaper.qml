pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Draws a portrait wallpaper from ~/.config/omarchy/backgrounds/<theme>/vertical/
// on every vertical monitor (height > width) while enabled. Event-driven only:
// watches theme.name via FileView and background directory via inotifywait, with
// zero fallback polling timers.
Item {
    id: root

    property bool active: false

    readonly property string home: Quickshell.env("HOME") || ""
    property string imagePath: ""
    property string verticalFolderPath: ""
    property int verticalImageCount: 0

    readonly property var verticalScreens: {
        var screens = Quickshell.screens
        var out = []
        for (let i = 0; i < screens.length; i++) {
            let s = screens[i]
            if (s && s.name !== "FALLBACK" && s.width > 0 && s.height > 0 && s.height > s.width) {
                out.push(s)
            }
        }
        return out
    }
    readonly property bool hasVerticalScreen: root.verticalScreens.length > 0
    readonly property bool engaged: root.active && root.hasVerticalScreen

    onEngagedChanged: {
        if (engaged) {
            resolve()
        } else {
            imagePath = ""
            settleTimer.stop()
        }
    }

    function resolve() {
        if (!root.engaged) return
        if (!resolveProc.running) resolveProc.running = true
    }

    FileView {
        id: themeNameFile
        path: root.home + "/.local/state/omarchy/current/theme.name"
        watchChanges: root.engaged
        printErrors: false
        onFileChanged: settleTimer.restart()
        onLoaded: if (root.engaged) settleTimer.restart()
    }

    Process {
        id: watchProc
        running: root.engaged
        command: [
            "bash", "-c",
            'command -v inotifywait >/dev/null || exit 0; ' +
            'dirs=("$1/.local/state/omarchy/current"); ' +
            '[[ -d "$1/.config/omarchy/backgrounds" ]] && dirs+=("$1/.config/omarchy/backgrounds"); ' +
            'exec inotifywait -m -q -r -e create,moved_to,moved_from,delete,close_write --format x "${dirs[@]}"',
            "watch-vertical-bg", root.home
        ]
        stdout: SplitParser {
            onRead: settleTimer.restart()
        }
    }

    // One-shot non-repeating debounce timer coalescing theme/background inotify bursts.
    Timer {
        id: settleTimer
        interval: 300
        repeat: false
        onTriggered: root.resolve()
    }

    Process {
        id: resolveProc
        command: [
            "bash", "-c",
            'theme=$(cat "$1/.local/state/omarchy/current/theme.name" 2>/dev/null | tr -d "\\r\\n") || exit 0; ' +
            '[[ -n $theme ]] || exit 0; ' +
            'dir="$1/.config/omarchy/backgrounds/$theme/vertical"; ' +
            'echo "DIR:$dir"; ' +
            '[[ -d $dir ]] || { echo "COUNT:0"; exit 0; }; ' +
            'current=$(basename "$(readlink -f "$1/.local/state/omarchy/current/background" 2>/dev/null)" 2>/dev/null); ' +
            'current=${current%.*}; ' +
            'mapfile -t images < <(find "$dir" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \\) | sort); ' +
            'echo "COUNT:${#images[@]}"; ' +
            'for image in "${images[@]}"; do name=$(basename "$image"); ' +
            '[[ ${name%.*} == "$current" ]] && { echo "PATH:$image"; exit 0; }; done; ' +
            '[[ ${#images[@]} -gt 0 ]] && echo "PATH:${images[0]}"',
            "resolve-vertical-bg", root.home
        ]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                var dir = ""
                var count = 0
                var path = ""
                var lines = String(text || "").split("\n")
                for (let i = 0; i < lines.length; i++) {
                    let line = lines[i].trim()
                    if (line.indexOf("DIR:") === 0) dir = line.slice(4)
                    else if (line.indexOf("COUNT:") === 0) count = Math.max(0, parseInt(line.slice(6), 10) || 0)
                    else if (line.indexOf("PATH:") === 0) path = line.slice(5)
                }
                if (path.length > 4096 || path.indexOf("\n") >= 0) path = ""
                root.verticalFolderPath = dir
                root.verticalImageCount = count
                if (root.engaged && path !== root.imagePath) {
                    root.imagePath = path
                }
            }
        }
    }

    Variants {
        model: (root.engaged && root.imagePath !== "") ? root.verticalScreens : []

        PanelWindow {
            id: window
            required property var modelData

            screen: modelData
            visible: true
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "hazem-vertical-background"
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}

            Image {
                anchors.fill: parent
                source: root.imagePath !== ""
                    ? "file://" + encodeURI(root.imagePath).replace(/#/g, "%23").replace(/\?/g, "%3F")
                    : ""
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: Math.ceil(window.width * window.modelData.devicePixelRatio)
                sourceSize.height: Math.ceil(window.height * window.modelData.devicePixelRatio)
                asynchronous: true
                cache: false
                smooth: true
            }
        }
    }
}
