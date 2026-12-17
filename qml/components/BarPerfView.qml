import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Live JVM Performance Analyzer (CPU, RAM/Heap, Threads, Log Rate) + Freeze & Exception-Spam Watchdog
Item {
    id: perfRoot
    objectName: "barPerfView"

    readonly property var activeInst: blaze.activeBarInstance || ({})
    readonly property bool attached: barTelemetry.processAttached
    readonly property real ramRatio: barTelemetry.ramAllocatedMb > 0
                                     ? Math.min(1.0, barTelemetry.ramUsedMb / barTelemetry.ramAllocatedMb)
                                     : 0.0
    readonly property real sysRamRatio: barTelemetry.sysRamTotalMb > 0
                                        ? Math.min(1.0, barTelemetry.sysRamUsedMb / barTelemetry.sysRamTotalMb)
                                        : 0.0

    component SparklineGraph: Canvas {
        id: graph
        property var samples: []
        property real maxValue: 100.0
        property color lineColor: blaze.accentBright
        property color fillColor: blaze.accentTint

        onSamplesChanged: requestPaint()
        onMaxValueChanged: requestPaint()
        onLineColorChanged: requestPaint()
        onWidthChanged: requestPaint()

        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)

            // Subtle horizontal guide lines
            ctx.strokeStyle = blaze.themeBorderSubtle
            ctx.lineWidth = 1
            for (var g = 1; g <= 2; ++g) {
                var gy = Math.round((height / 3) * g) + 0.5
                ctx.beginPath()
                ctx.moveTo(0, gy)
                ctx.lineTo(width, gy)
                ctx.stroke()
            }

            var data = samples || []
            if (data.length < 2) return

            var maxV = Math.max(1.0, maxValue)
            var count = 60
            var stepX = width / (count - 1)
            var startSlot = count - data.length

            // Area fill
            ctx.beginPath()
            for (var i = 0; i < data.length; ++i) {
                var x = (startSlot + i) * stepX
                var norm = Math.max(0.0, Math.min(1.0, Number(data[i]) / maxV))
                var y = height - 2 - norm * (height - 6)
                if (i === 0) ctx.moveTo(x, y)
                else ctx.lineTo(x, y)
            }
            ctx.lineTo((startSlot + data.length - 1) * stepX, height)
            ctx.lineTo(startSlot * stepX, height)
            ctx.closePath()
            ctx.fillStyle = fillColor
            ctx.fill()

            // Crisp top stroke
            ctx.beginPath()
            for (var j = 0; j < data.length; ++j) {
                var x2 = (startSlot + j) * stepX
                var norm2 = Math.max(0.0, Math.min(1.0, Number(data[j]) / maxV))
                var y2 = height - 2 - norm2 * (height - 6)
                if (j === 0) ctx.moveTo(x2, y2)
                else ctx.lineTo(x2, y2)
            }
            ctx.strokeStyle = lineColor
            ctx.lineWidth = 1.6
            ctx.stroke()
        }
    }

    ScrollView {
        anchors.fill: parent
        anchors.margins: 12
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        background: Item {}

        ColumnLayout {
            width: parent.width
            spacing: 10

            // =================================================================
            // HEADER + LIVE PROCESS STATUS
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: "PERFORMANCE"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 11
                    Layout.fillWidth: true
                }

                Rectangle {
                    implicitWidth: stRow.implicitWidth + 12
                    implicitHeight: 20
                    radius: blaze.themeRadiusSmall
                    color: !perfRoot.attached
                           ? blaze.themeBgInput
                           : (barTelemetry.windowResponding ? blaze.themeSuccessBg : blaze.themeDangerBg)
                    border.color: !perfRoot.attached
                                  ? blaze.themeBorder
                                  : (barTelemetry.windowResponding ? blaze.themeSuccessBorder : blaze.themeDangerBorder)
                    border.width: 1

                    Row {
                        id: stRow
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle {
                            width: 6; height: 6; radius: 3
                            anchors.verticalCenter: parent.verticalCenter
                            color: !perfRoot.attached
                                   ? blaze.themeTextDim
                                   : (barTelemetry.windowResponding ? blaze.themeSuccessFg : blaze.themeDangerFg)
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: !perfRoot.attached
                                  ? "IDLE"
                                  : (barTelemetry.windowResponding ? ("PID " + barTelemetry.processPid) : "NOT RESPONDING")
                            color: !perfRoot.attached
                                   ? blaze.themeTextMuted
                                   : (barTelemetry.windowResponding ? blaze.themeSuccessFg : blaze.themeDangerFg)
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 8
                            font.weight: Font.Bold
                        }
                    }
                }
            }

            // =================================================================
            // 1. CPU TELEMETRY CARD + 60s SPARKLINE
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: cpuCol.implicitHeight + 20
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard
                    border.color: blaze.themeBorder
                    border.width: 1
                }

                ColumnLayout {
                    id: cpuCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "JVM CPU USAGE"
                            color: blaze.themeTextMuted
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                            Layout.fillWidth: true
                        }
                        Text {
                            text: perfRoot.attached ? (barTelemetry.cpuPercent.toFixed(1) + "%") : "--"
                            color: barTelemetry.cpuPercent >= 80 ? blaze.themeDangerFg : blaze.accentSoft
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 13
                            font.weight: Font.Bold
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 62
                        radius: blaze.themeRadiusSmall
                        color: blaze.themeBgInput
                        border.color: blaze.themeBorderSubtle
                        border.width: 1
                        clip: true

                        SparklineGraph {
                            anchors.fill: parent
                            anchors.margins: 3
                            samples: barTelemetry.cpuHistory
                            maxValue: 100.0
                            lineColor: barTelemetry.cpuPercent >= 80 ? "#EF4444" : blaze.accentBright
                            fillColor: barTelemetry.cpuPercent >= 80 ? Qt.alpha("#EF4444", 0.22) : blaze.accentTint
                        }
                    }
                }
            }

            // =================================================================
            // 2. RAM / JVM HEAP CARD + 60s SPARKLINE
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: ramCol.implicitHeight + 20
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgCard
                    border.color: blaze.themeBorder
                    border.width: 1
                }

                ColumnLayout {
                    id: ramCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "JVM MEMORY"
                            color: blaze.themeTextMuted
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                            Layout.fillWidth: true
                        }
                        Text {
                            text: perfRoot.attached
                                  ? (barTelemetry.ramUsedMb + " / " + barTelemetry.ramAllocatedMb + " MB")
                                  : ("Alloc: " + barTelemetry.ramAllocatedMb + " MB")
                            color: perfRoot.ramRatio > 0.90 ? blaze.themeDangerFg : blaze.themeTextPrimary
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                        }
                    }

                    // Allocated RAM progress bar
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 7
                        radius: 3
                        color: blaze.themeBgInput
                        border.color: blaze.themeBorderSubtle
                        border.width: 1
                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.margins: 1
                            radius: 2
                            width: Math.max(0, Math.round((parent.width - 2) * perfRoot.ramRatio))
                            color: perfRoot.ramRatio > 0.90
                                   ? "#EF4444"
                                   : (perfRoot.ramRatio > 0.75 ? "#EAB308" : "#4ADE80")
                            Behavior on width { NumberAnimation { duration: 250 } }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Peak: " + (barTelemetry.ramPeakMb > 0 ? (barTelemetry.ramPeakMb + " MB") : "--")
                            color: blaze.themeTextMuted
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: "System: " + (barTelemetry.sysRamTotalMb > 0
                                  ? ((barTelemetry.sysRamUsedMb / 1024).toFixed(1) + " / " + (barTelemetry.sysRamTotalMb / 1024).toFixed(1) + " GB")
                                  : "--")
                            color: blaze.themeTextMuted
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 56
                        radius: blaze.themeRadiusSmall
                        color: blaze.themeBgInput
                        border.color: blaze.themeBorderSubtle
                        border.width: 1
                        clip: true

                        SparklineGraph {
                            anchors.fill: parent
                            anchors.margins: 3
                            samples: barTelemetry.ramHistory
                            maxValue: Math.max(barTelemetry.ramAllocatedMb, barTelemetry.ramPeakMb, 1024)
                            lineColor: "#4ADE80"
                            fillColor: Qt.alpha("#4ADE80", 0.18)
                        }
                    }
                }
            }

            // =================================================================
            // 3. COMPACT PROCESS STATS ROW (UPTIME / THREADS / LOG RATE)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: [
                        { label: "UPTIME",   val: barTelemetry.uptimeText },
                        { label: "THREADS",  val: perfRoot.attached ? String(barTelemetry.threadCount) : "--" },
                        { label: "LOG RATE", val: barTelemetry.linesPerSec + " /s" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 46
                        color: blaze.themeBgFrame
                        radius: blaze.themeRadiusControl
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: blaze.themeFrameWidth
                            radius: blaze.themeRadiusControl
                            color: blaze.themeBgCard
                            border.color: blaze.themeBorderSubtle
                            border.width: 1
                        }
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 2
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.label
                                color: blaze.themeTextMuted
                                font.family: blaze.pixelFontFamily
                                font.pixelSize: 8
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.val
                                color: blaze.themeTextPrimary
                                font.family: blaze.monoFontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                            }
                        }
                    }
                }
            }

            // =================================================================
            // 4. FREEZE & EXCEPTION-SPAM WATCHDOG CARD
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: wdCol.implicitHeight + 20
                color: blaze.themeBgFrame
                radius: blaze.themeRadiusCard

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: blaze.themeFrameWidth
                    radius: blaze.themeRadiusCard
                    color: barTelemetry.watchdogAlertActive ? blaze.themeDangerBg : blaze.themeBgCard
                    border.color: barTelemetry.watchdogAlertActive ? blaze.themeDangerBorder : blaze.themeBorder
                    border.width: 1
                }

                ColumnLayout {
                    id: wdCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "FREEZE & SPAM WATCHDOG"
                            color: barTelemetry.watchdogAlertActive ? blaze.themeDangerFg : blaze.themeTextMuted
                            font.family: blaze.pixelFontFamily
                            font.pixelSize: 9
                            Layout.fillWidth: true
                        }
                        Text {
                            text: barTelemetry.watchdogAlertActive ? "ALERT" : "HEALTHY"
                            color: barTelemetry.watchdogAlertActive ? blaze.themeDangerFg : blaze.themeSuccessFg
                            font.family: blaze.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Bold
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: {
                            if (barTelemetry.watchdogAlertActive) {
                                return barTelemetry.watchdogTitle + " — " + barTelemetry.watchdogDetail
                            }
                            if (!perfRoot.attached) {
                                return "Monitoring starts automatically while Minecraft is running."
                            }
                            return "Window responding · Error rate: " + barTelemetry.errorsPerSec + " err/s (Total errors: " + barTelemetry.errorCount + ")"
                        }
                        color: barTelemetry.watchdogAlertActive ? blaze.themeDangerFg : blaze.themeTextSecondary
                        font.family: blaze.monoFontFamily
                        font.pixelSize: 9
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        TactileButton {
                            Layout.fillWidth: true
                            text: "Analyze Crash / Log"
                            variant: "primary"
                            fontSize: 9
                            implicitHeight: 30
                            onClicked: {
                                blaze.focusMainLauncherWindow()
                                blaze.analyzeLatestInstanceCrash(-1)
                            }
                        }

                        TactileButton {
                            Layout.fillWidth: true
                            text: "Kill Process"
                            variant: "danger"
                            fontSize: 9
                            implicitHeight: 30
                            enabledButton: perfRoot.attached || Boolean(perfRoot.activeInst.isRunning)
                            onClicked: {
                                if (!barTelemetry.forceKillGame() && perfRoot.activeInst.id) {
                                    blaze.stopInstance(perfRoot.activeInst.id)
                                }
                            }
                        }
                    }
                }
            }

            Item { Layout.preferredHeight: 6 }
        }
    }
}
