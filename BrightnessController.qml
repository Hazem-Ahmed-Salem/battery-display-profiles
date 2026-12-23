import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    property var queue: []
    property var currentJob: null
    property var failedMonitors: ({})

    readonly property bool busy: commandProcess.running || queue.length > 0

    signal brightnessRead(string entryId, string source, int percent)
    signal brightnessWritten(string entryId, string source, int percent)
    signal brightnessFailed(string entryId, string op, string error)
    signal queueDrained()

    function enqueueRead(entryId, monitorName, source) {
        if (!entryId || !monitorName || !source) return false
        if (failedMonitors[entryId]) return false

        for (var i = 0; i < queue.length; i++) {
            var q = queue[i]
            if (q.op === "read" && q.entryId === entryId && q.source === source) {
                return true
            }
        }
        if (currentJob && currentJob.op === "read" && currentJob.entryId === entryId && currentJob.source === source) {
            return true
        }

        queue = queue.concat([{
            op: "read",
            entryId: entryId,
            monitorName: monitorName,
            source: source,
            percent: -1
        }])
        processNext()
        return true
    }

    function enqueueWrite(entryId, monitorName, source, percent) {
        if (!entryId || !monitorName || !source) return false
        if (failedMonitors[entryId]) return false

        var clamped = Math.max(0, Math.min(100, Math.round(Number(percent))))
        if (isNaN(clamped)) return false

        var nextQueue = []
        for (var i = 0; i < queue.length; i++) {
            var q = queue[i]
            if (q.op === "write" && q.entryId === entryId && q.source === source) {
                continue
            }
            nextQueue.push(q)
        }
        nextQueue.push({
            op: "write",
            entryId: entryId,
            monitorName: monitorName,
            source: source,
            percent: clamped
        })
        queue = nextQueue
        processNext()
        return true
    }

    function processNext() {
        if (commandProcess.running || currentJob !== null) return
        if (queue.length === 0) {
            queueDrained()
            return
        }

        var job = queue[0]
        queue = queue.slice(1)
        currentJob = job

        if (job.op === "read") {
            commandProcess.command = [
                "omarchy-brightness-display",
                "--no-osd",
                "--monitor",
                job.monitorName
            ]
        } else {
            commandProcess.command = [
                "omarchy-brightness-display",
                "--no-osd",
                "--monitor",
                job.monitorName,
                String(job.percent) + "%"
            ]
        }

        commandProcess.running = true
    }

    function markFailed(job, errorMsg) {
        var nextFailed = Object.assign({}, failedMonitors)
        if (!nextFailed[job.entryId]) {
            nextFailed[job.entryId] = true
            failedMonitors = nextFailed
            console.warn(
                "[Battery Display Profiles] Brightness memory disabled for session on",
                job.monitorName + ":",
                errorMsg
            )
        }
        brightnessFailed(job.entryId, job.op, errorMsg)
    }

    Process {
        id: commandProcess

        stdout: StdioCollector {
            id: stdoutCollector
            waitForEnd: true
        }

        stderr: StdioCollector {
            id: stderrCollector
            waitForEnd: true
        }

        onExited: function(exitCode) {
            var job = root.currentJob
            root.currentJob = null
            if (!job) {
                root.processNext()
                return
            }

            if (exitCode !== 0) {
                var err = String(stderrCollector.text || "").trim()
                if (err === "") err = "omarchy-brightness-display exited with code " + exitCode
                root.markFailed(job, err)
                root.processNext()
                return
            }

            if (job.op === "read") {
                var rawOut = String(stdoutCollector.text || "").trim()
                var val = parseInt(rawOut, 10)
                if (isNaN(val) || val < 0 || val > 100) {
                    root.markFailed(job, "Unexpected brightness output: " + rawOut)
                } else {
                    console.log(
                        "[Battery Display Profiles] Read brightness for",
                        job.monitorName,
                        "(" + job.source + "):",
                        val + "%"
                    )
                    root.brightnessRead(job.entryId, job.source, val)
                }
            } else {
                console.log(
                    "[Battery Display Profiles] Restored brightness for",
                    job.monitorName,
                    "(" + job.source + "):",
                    job.percent + "%"
                )
                root.brightnessWritten(job.entryId, job.source, job.percent)
            }

            root.processNext()
        }
    }
}
