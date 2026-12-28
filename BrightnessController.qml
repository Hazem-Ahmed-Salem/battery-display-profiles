import QtQuick
import Quickshell.Io

Item {
    id: root

    property var queue: []
    property var currentJob: null
    property var retryJob: null
    property var failedMonitors: ({})

    readonly property bool busy:
        commandProcess.running || queue.length > 0 || retryTimer.running || retryJob !== null

    signal brightnessRead(string entryId, string monitorName, string source, int percent)
    signal brightnessWritten(string entryId, string monitorName, string source, int percent)
    signal brightnessFailed(string entryId, string monitorName, string op, string error)
    signal queueDrained()

    function isUiOrDimSource(source) {
        return source === "ui" || source === "uiLinked" ||
            source === "dimRead" || source === "dimWrite" || source === "dimRestore"
    }

    function readMonitorOnce(monitorName, source) {
        if (!monitorName || !source) return false
        return enqueueRead("mon:" + monitorName, monitorName, source)
    }

    function writeMonitorOnce(monitorName, source, percent) {
        if (!monitorName || !source) return false
        return enqueueWrite("mon:" + monitorName, monitorName, source, percent)
    }

    function clearFailed(entryId) {
        if (!entryId || !failedMonitors[entryId]) return false
        var nextFailed = Object.assign({}, failedMonitors)
        delete nextFailed[entryId]
        failedMonitors = nextFailed
        console.log(
            "[Battery Display Profiles] Cleared brightness failure lockout for",
            entryId
        )
        return true
    }

    function clearAllFailed() {
        if (Object.keys(failedMonitors).length === 0) return false
        failedMonitors = ({})
        console.log("[Battery Display Profiles] Cleared all brightness failure lockouts")
        return true
    }

    function enqueueRead(entryId, monitorName, source) {
        if (!entryId || !monitorName || !source) return false
        if (failedMonitors[entryId] && !isUiOrDimSource(source)) return false

        for (let i = 0; i < queue.length; i++) {
            let q = queue[i]
            if (q.op === "read" && q.monitorName === monitorName && q.source === source) {
                return true
            }
        }
        if (currentJob && currentJob.op === "read" && currentJob.monitorName === monitorName && currentJob.source === source) {
            return true
        }
        if (retryJob && retryJob.op === "read" && retryJob.monitorName === monitorName && retryJob.source === source) {
            return true
        }

        queue = queue.concat([{
            op: "read",
            entryId: entryId,
            monitorName: monitorName,
            source: source,
            percent: -1,
            retried: false
        }])
        processNext()
        return true
    }

    function enqueueWrite(entryId, monitorName, source, percent) {
        if (!entryId || !monitorName || !source) return false
        if (failedMonitors[entryId] && !isUiOrDimSource(source)) return false

        var clamped = Math.max(0, Math.min(100, Math.round(Number(percent))))
        if (isNaN(clamped)) return false

        var nextQueue = []
        for (let i = 0; i < queue.length; i++) {
            let q = queue[i]
            if (q.op === "write" && q.monitorName === monitorName && q.source === source) {
                continue
            }
            nextQueue.push(q)
        }
        if (retryJob && retryJob.op === "write" && retryJob.monitorName === monitorName && retryJob.source === source) {
            retryTimer.stop()
            retryJob = null
        }
        nextQueue.push({
            op: "write",
            entryId: entryId,
            monitorName: monitorName,
            source: source,
            percent: clamped,
            retried: false
        })
        queue = nextQueue
        processNext()
        return true
    }

    function processNext() {
        if (commandProcess.running || currentJob !== null) return
        if (queue.length === 0) {
            if (!retryTimer.running && retryJob === null) {
                queueDrained()
            }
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

    function handleJobFailure(job, errorMsg) {
        if (!job.retried && !isUiOrDimSource(job.source)) {
            let retryCopy = {
                op: job.op,
                entryId: job.entryId,
                monitorName: job.monitorName,
                source: job.source,
                percent: job.percent,
                retried: true
            }
            console.warn(
                "[Battery Display Profiles] Brightness",
                job.op,
                "failed on",
                job.monitorName + "; retrying once in 500ms:",
                errorMsg
            )
            if (retryJob === null) {
                retryJob = retryCopy
                retryTimer.restart()
            } else {
                queue = queue.concat([retryCopy])
            }
            return
        }
        if (isUiOrDimSource(job.source)) {
            brightnessFailed(job.entryId, job.monitorName, job.op, errorMsg)
            return
        }
        markFailed(job, errorMsg)
    }

    function markFailed(job, errorMsg) {
        var nextFailed = Object.assign({}, failedMonitors)
        if (!nextFailed[job.entryId]) {
            nextFailed[job.entryId] = true
            failedMonitors = nextFailed
            console.warn(
                "[Battery Display Profiles] Brightness memory disabled until reconnect/toggle on",
                job.monitorName + ":",
                errorMsg
            )
        }
        brightnessFailed(job.entryId, job.monitorName, job.op, errorMsg)
    }

    // One-shot non-repeating retry delay for transient DDC/CI failures after wake or mode switch.
    Timer {
        id: retryTimer
        interval: 500
        repeat: false
        onTriggered: {
            var job = root.retryJob
            root.retryJob = null
            if (job && !root.failedMonitors[job.entryId]) {
                root.queue = [job].concat(root.queue)
            }
            root.processNext()
        }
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
                let err = String(stderrCollector.text || "").trim()
                if (err === "") err = "omarchy-brightness-display exited with code " + exitCode
                root.handleJobFailure(job, err)
                root.processNext()
                return
            }

            if (job.op === "read") {
                let rawOut = String(stdoutCollector.text || "").trim()
                let val = parseInt(rawOut, 10)
                if (isNaN(val) || val < 0 || val > 100) {
                    root.handleJobFailure(job, "Unexpected brightness output: " + rawOut)
                } else {
                    console.log(
                        "[Battery Display Profiles] Read brightness for",
                        job.monitorName,
                        "(" + job.source + "):",
                        val + "%"
                    )
                    root.brightnessRead(job.entryId, job.monitorName, job.source, val)
                }
            } else {
                console.log(
                    "[Battery Display Profiles] Restored brightness for",
                    job.monitorName,
                    "(" + job.source + "):",
                    job.percent + "%"
                )
                root.brightnessWritten(job.entryId, job.monitorName, job.source, job.percent)
            }

            root.processNext()
        }
    }
}
