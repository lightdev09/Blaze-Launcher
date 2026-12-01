import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: cropModal
    anchors.centerIn: Overlay.overlay
    width: 688
    height: 540
    padding: 20
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 140; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: 160; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 95; easing.type: Easing.InQuad }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.97; duration: 95; easing.type: Easing.InQuad }
        }
    }

    // "icon" (1:1 square) or "banner" (4.25:1 Hero Banner aspect)
    property string cropMode: "icon"
    property string originalSourcePath: ""
    property string previewImageUrl: ""

    property real zoom: 1.0
    property real panX: 0.0
    property real panY: 0.0

    readonly property real stageW: Math.max(100, cropStage.width)
    readonly property real stageH: Math.max(100, cropStage.height)
    readonly property real cropW: cropMode === "icon" ? 264 : Math.min(584, stageW - 48)
    readonly property real cropH: cropMode === "icon" ? 264 : Math.round(cropW / 4.23)
    readonly property real cropX: (stageW - cropW) * 0.5
    readonly property real cropY: (stageH - cropH) * 0.5

    readonly property real natW: Math.max(1, srcImage.sourceSize.width)
    readonly property real natH: Math.max(1, srcImage.sourceSize.height)
    readonly property real baseScale: Math.max(cropW / natW, cropH / natH)
    readonly property real dispW: natW * baseScale * zoom
    readonly property real dispH: natH * baseScale * zoom
    readonly property real maxPanX: Math.max(0, (dispW - cropW) * 0.5)
    readonly property real maxPanY: Math.max(0, (dispH - cropH) * 0.5)

    readonly property real imgX: cropX + (cropW - dispW) * 0.5 + panX
    readonly property real imgY: cropY + (cropH - dispH) * 0.5 + panY

    signal cropApplied(string mode, string sourcePath, real nx, real ny, real nw, real nh)

    function openFor(mode, fileUrlOrPath) {
        var preview = blaze.prepareCropPreviewUrl(fileUrlOrPath)
        if (!preview || preview.length === 0) return
        cropMode = mode
        originalSourcePath = fileUrlOrPath
        previewImageUrl = preview
        zoom = 1.0
        panX = 0.0
        panY = 0.0
        zoomSlider.value = 1.0
        cropModal.open()
    }

    function clampPan() {
        var mx = Math.max(0, (natW * baseScale * zoom - cropW) * 0.5)
        var my = Math.max(0, (natH * baseScale * zoom - cropH) * 0.5)
        panX = Math.max(-mx, Math.min(mx, panX))
        panY = Math.max(-my, Math.min(my, panY))
    }

    function setZoomAnchored(newZoom) {
        var clamped = Math.max(1.0, Math.min(4.0, newZoom))
        if (Math.abs(clamped - zoom) < 0.0005) return
        var ratio = clamped / Math.max(0.001, zoom)
        zoom = clamped
        panX = panX * ratio
        panY = panY * ratio
        clampPan()
        if (Math.abs(zoomSlider.value - zoom) > 0.005) {
            zoomSlider.value = zoom
        }
    }

    function resetFraming() {
        zoom = 1.0
        panX = 0.0
        panY = 0.0
        zoomSlider.value = 1.0
    }

    Overlay.modal: Rectangle { color: blaze.themeOverlayScrim }
    background: Rectangle {
        color: blaze.themeBgFrame
        Rectangle {
            anchors.fill: parent
            anchors.margins: blaze.themeFrameWidth
            radius: blaze.themeRadiusCard
            color: blaze.themeBgCard
            border.color: blaze.themeBorderStrong
            border.width: 1
        }
    }

    contentItem: ColumnLayout {
        spacing: 14

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: cropModal.cropMode === "icon" ? "Crop Instance Icon (1:1)" : "Crop Hero Banner"
                    color: blaze.themeTextPrimary
                    font.family: blaze.pixelFontFamily
                    font.pixelSize: 15
                    Layout.fillWidth: true
                }
                Text {
                    text: "Drag image to reposition, scroll or slide to zoom. Cropped frame matches exact " +
                          (cropModal.cropMode === "icon" ? "square icon slot." : "Hero Banner aspect ratio.")
                    color: blaze.themeTextMuted
                    font.family: blaze.uiFontFamily
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            TactileButton {
                text: ""
                iconKind: "close"
                variant: "ghost"
                implicitWidth: 34
                implicitHeight: 34
                ToolTip.visible: isHovered
                ToolTip.delay: 300
                ToolTip.text: "Close"
                onClicked: cropModal.close()
            }
        }

        // Interactive Crop Viewport
        Rectangle {
            id: stageOuter
            Layout.fillWidth: true
            Layout.preferredHeight: 348
            color: blaze.themeBgFrame
            radius: blaze.themeRadiusCard

            Item {
                id: cropStage
                anchors.fill: parent
                anchors.margins: blaze.themeFrameWidth
                clip: true

                Rectangle {
                    anchors.fill: parent
                    radius: blaze.themeRadiusCard
                    color: blaze.themeBgWindow
                }

                // Source Image positioned by cover scale + zoom + pan
                Image {
                    id: srcImage
                    source: cropModal.previewImageUrl
                    x: cropModal.imgX
                    y: cropModal.imgY
                    width: cropModal.dispW
                    height: cropModal.dispH
                    fillMode: Image.Stretch
                    smooth: true
                    cache: false
                    onStatusChanged: {
                        if (status === Image.Ready) {
                            cropModal.clampPan()
                        }
                    }
                }

                // 4 Dimmed Outer Vignette Rectangles around the Crop Window
                Rectangle {
                    x: 0; y: 0
                    width: cropStage.width
                    height: Math.max(0, cropModal.cropY)
                    color: "#BF07090E"
                }
                Rectangle {
                    x: 0; y: cropModal.cropY + cropModal.cropH
                    width: cropStage.width
                    height: Math.max(0, cropStage.height - (cropModal.cropY + cropModal.cropH))
                    color: "#BF07090E"
                }
                Rectangle {
                    x: 0; y: cropModal.cropY
                    width: Math.max(0, cropModal.cropX)
                    height: cropModal.cropH
                    color: "#BF07090E"
                }
                Rectangle {
                    x: cropModal.cropX + cropModal.cropW; y: cropModal.cropY
                    width: Math.max(0, cropStage.width - (cropModal.cropX + cropModal.cropW))
                    height: cropModal.cropH
                    color: "#BF07090E"
                }

                // Crisp Orange Blaze Crop Frame + Rule-of-Thirds Guides + Corner Brackets
                Rectangle {
                    x: cropModal.cropX
                    y: cropModal.cropY
                    width: cropModal.cropW
                    height: cropModal.cropH
                    color: "transparent"
                    border.width: 2
                    border.color: blaze.accentBright

                    // Subtle rule-of-thirds grid lines
                    Rectangle { x: parent.width / 3; y: 2; width: 1; height: parent.height - 4; color: "#38FFFFFF" }
                    Rectangle { x: parent.width * 2 / 3; y: 2; width: 1; height: parent.height - 4; color: "#38FFFFFF" }
                    Rectangle { x: 2; y: parent.height / 3; width: parent.width - 4; height: 1; color: "#38FFFFFF" }
                    Rectangle { x: 2; y: parent.height * 2 / 3; width: parent.width - 4; height: 1; color: "#38FFFFFF" }

                    // Bright corner accent ticks
                    Rectangle { x: -1; y: -1; width: 14; height: 3; color: blaze.accentSoft }
                    Rectangle { x: -1; y: -1; width: 3; height: 14; color: blaze.accentSoft }
                    Rectangle { x: parent.width - 13; y: -1; width: 14; height: 3; color: blaze.accentSoft }
                    Rectangle { x: parent.width - 2; y: -1; width: 3; height: 14; color: blaze.accentSoft }
                    Rectangle { x: -1; y: parent.height - 2; width: 14; height: 3; color: blaze.accentSoft }
                    Rectangle { x: -1; y: parent.height - 13; width: 3; height: 14; color: blaze.accentSoft }
                    Rectangle { x: parent.width - 13; y: parent.height - 2; width: 14; height: 3; color: blaze.accentSoft }
                    Rectangle { x: parent.width - 2; y: parent.height - 13; width: 3; height: 14; color: blaze.accentSoft }
                }

                // Drag-to-Pan & Wheel-to-Zoom Interaction
                MouseArea {
                    id: dragArea
                    anchors.fill: parent
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    property real lastX: 0
                    property real lastY: 0

                    onPressed: function(mouse) {
                        lastX = mouse.x
                        lastY = mouse.y
                    }
                    onPositionChanged: function(mouse) {
                        if (!pressed) return
                        cropModal.panX += (mouse.x - lastX)
                        cropModal.panY += (mouse.y - lastY)
                        lastX = mouse.x
                        lastY = mouse.y
                        cropModal.clampPan()
                    }
                    onWheel: function(wheel) {
                        var step = wheel.angleDelta.y > 0 ? 0.14 : -0.14
                        cropModal.setZoomAnchored(cropModal.zoom + step)
                    }
                }
            }
        }

        // Zoom Slider Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: "ZOOM"
                color: blaze.themeTextMuted
                font.family: blaze.pixelFontFamily
                font.pixelSize: 10
            }

            Slider {
                id: zoomSlider
                Layout.fillWidth: true
                from: 1.0
                to: 4.0
                stepSize: 0.01
                value: 1.0
                onMoved: cropModal.setZoomAnchored(value)

                background: Rectangle {
                    x: zoomSlider.leftPadding
                    y: zoomSlider.topPadding + zoomSlider.availableHeight / 2 - 5
                    width: zoomSlider.availableWidth
                    height: 10
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusCard
                        color: blaze.themeBgInput
                        Rectangle {
                            width: zoomSlider.visualPosition * parent.width
                            height: parent.height
                            color: blaze.accentColor
                        }
                    }
                }
                handle: Rectangle {
                    x: zoomSlider.leftPadding + zoomSlider.visualPosition * (zoomSlider.availableWidth - width)
                    y: zoomSlider.topPadding + zoomSlider.availableHeight / 2 - height / 2
                    implicitWidth: 14
                    implicitHeight: 22
                    color: blaze.themeBgFrame
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: blaze.themeFrameWidth
                        radius: blaze.themeRadiusControl
                        color: blaze.themeTextPrimary
                        border.color: blaze.accentBright
                        border.width: 1
                    }
                }
            }

            Text {
                Layout.preferredWidth: 46
                horizontalAlignment: Text.AlignRight
                text: cropModal.zoom.toFixed(2) + "x"
                color: blaze.accentSoft
                font.family: blaze.monoFontFamily
                font.pixelSize: 12
                font.weight: Font.Bold
            }

            TactileButton {
                text: "Reset"
                variant: "ghost"
                fontSize: 10
                implicitHeight: 32
                onClicked: cropModal.resetFraming()
            }
        }

        // Bottom Actions
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Text {
                text: "Output: " + Math.round((cropModal.cropW / Math.max(1, cropModal.dispW)) * cropModal.natW) +
                      " x " + Math.round((cropModal.cropH / Math.max(1, cropModal.dispH)) * cropModal.natH) + " px"
                color: blaze.themeTextMuted
                font.family: blaze.monoFontFamily
                font.pixelSize: 11
                Layout.fillWidth: true
            }

            TactileButton {
                text: "Cancel"
                variant: "ghost"
                fontSize: 11
                implicitHeight: 38
                onClicked: cropModal.close()
            }

            TactileButton {
                text: "Apply Crop"
                variant: "primary"
                fontSize: 11
                implicitWidth: 148
                implicitHeight: 38
                enabledButton: srcImage.status === Image.Ready
                onClicked: {
                    var nx = (cropModal.cropX - cropModal.imgX) / Math.max(1, cropModal.dispW)
                    var ny = (cropModal.cropY - cropModal.imgY) / Math.max(1, cropModal.dispH)
                    var nw = cropModal.cropW / Math.max(1, cropModal.dispW)
                    var nh = cropModal.cropH / Math.max(1, cropModal.dispH)
                    cropModal.cropApplied(cropModal.cropMode, cropModal.originalSourcePath, nx, ny, nw, nh)
                    cropModal.close()
                }
            }
        }
    }
}
