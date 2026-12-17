import QtQuick

Item {
    id: icon
    required property string kind
    property color ink: blaze.themeTextPrimary
    implicitWidth: 20
    implicitHeight: 20
    property string blockIcon: ""
    property int stackSize: 64
    readonly property bool isUnit: kind === "Stacks" || kind === "Chests" || kind === "Shulkers"

    Image {
        id: sprite
        anchors.fill: parent
        visible: icon.isUnit
        source: !icon.isUnit ? "" : icon.kind === "Stacks" && icon.blockIcon ? icon.blockIcon
                : "image://materialunit/" + icon.kind + "/" + encodeURIComponent(blaze.selectedVersion)
        fillMode: Image.PreserveAspectFit
        smooth: false
        asynchronous: true
    }
    Text {
        z: 1
        visible: icon.kind === "Stacks"
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: -1
        anchors.bottomMargin: -1
        text: icon.stackSize
        color: "white"
        font.family: blaze.pixelFontFamily
        font.pixelSize: 10
        font.bold: !blaze.isVolcanicTheme
        style: Text.Outline
        styleColor: "#101010"
    }

    // Keep the compact glyphs available when no Minecraft client is installed.
    Canvas {
        anchors.fill: parent
        visible: !icon.isUnit || sprite.status === Image.Error
        property string kind: icon.kind
        property color ink: icon.ink
        property bool volcanic: blaze.isVolcanicTheme
        onVolcanicChanged: requestPaint()
        onKindChanged: requestPaint()
        onInkChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            const side = Math.min(width, height)
            ctx.translate((width - side) / 2, (height - side) / 2)
            ctx.scale(side / 20, side / 20)
            function rect(x, y, w, h, fill) {
                ctx.fillStyle = fill
                ctx.fillRect(x, y, w, h)
            }
            if (kind === "Chests") {
                rect(0,3,20,14,"#381f14")
                rect(1,4,18,12,"#ab5823")
                rect(1,4,18,3,"#ffc057")
                rect(2,9,16,6,"#e99035")
                rect(1,7,18,2,"#512c19")
                rect(8,6,4,6,"#4d382e")
                rect(9,6,2,5,"#eef5ff")
                rect(9,10,2,1,"#a0abbc")
            } else if (kind === "Shulkers") {
                rect(2,2,16,16,"#522570")
                rect(3,3,14,13,"#9754bb")
                rect(3,3,14,2,"#d59cef")
                rect(4,5,2,4,"#b473d5")
                rect(13,5,3,3,"#a963ce")
                rect(2,10,16,3,"#663285")
                rect(6,10,8,4,"#e2d4a1")
                rect(7,11,2,2,"#392447")
                rect(11,11,2,2,"#392447")
                rect(3,15,14,2,"#bf7dda")
            } else if (kind === "Stacks") {
                for (var i=0; i<3; ++i) {
                    var y = 12 - i*5
                    rect(2,y,16,6,"#253145")
                    rect(3,y,14,4,"#91a6c1")
                    rect(3,y,14,1,"#e3efff")
                    rect(13,y+1,4,3,"#586d88")
                }
            } else if (kind === "Exact") {
                rect(6,3,2,14,ink)
                rect(12,3,2,14,ink)
                rect(3,6,14,2,ink)
                rect(3,12,14,2,ink)
            } else if (kind === "pin" && volcanic) {
                ctx.scale(1.25, 1.25)
                for (let p = 0; p < 5; ++p) {
                    rect(7 + p, 1 + p, 3, 2, ink)
                    rect(2 + p, 5 + p, 2, 3, ink)
                    rect(1 + p, 13 - p, 2, 2, ink)
                }
                rect(6, 5, 5, 4, ink)
                rect(5, 7, 4, 3, ink)
            } else if (kind === "pin") {
                ctx.translate(10,10)
                ctx.rotate(Math.PI/4)
                ctx.translate(-10,-10)
                rect(5,1,10,2,ink)
                rect(7,3,6,6,ink)
                rect(5,9,10,2,ink)
                rect(3,11,14,2,ink)
                rect(9,13,2,6,ink)
            } else if (kind === "note") {
                rect(3,2,14,2,ink)
                rect(3,16,14,2,ink)
                rect(3,2,2,16,ink)
                rect(15,2,2,16,ink)
                rect(6,6,8,2,ink)
                rect(6,10,5,2,ink)
            } else if (kind === "list") {
                for (var j=3; j<17; j+=6) {
                    rect(1,j,3,3,ink)
                    rect(7,j,12,2,ink)
                }
            } else if (kind === "next") {
                ctx.translate(20,0)
                ctx.scale(-1,1)
                for (var n=0; n<4; ++n) {
                    rect(4+n*2,8-n*2,3,2,ink)
                    rect(4+n*2,10+n*2,3,2,ink)
                }
            }
        }
    }
}
