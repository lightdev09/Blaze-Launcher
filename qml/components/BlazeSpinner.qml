import QtQuick

// Voxel Blaze loading spinner with 3D-orbiting rotating Blaze rods & subtle ember sparks
Item {
    id: root

    property int size: 28
    property bool running: true
    property real orbitPhase: 0.0

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size

    NumberAnimation on orbitPhase {
        running: root.running && root.visible
        from: 0.0
        to: Math.PI * 2.0
        duration: 1700
        loops: Animation.Infinite
    }

    onOrbitPhaseChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            var ctx = getContext("2d")
            var w = width
            var h = height
            if (w <= 0 || h <= 0) return
            ctx.clearRect(0, 0, w, h)

            var cx = w * 0.5
            var cy = h * 0.52
            var s = Math.min(w, h)
            var phase = root.orbitPhase

            // Subtle orbital ring glow
            ctx.save()
            ctx.strokeStyle = "rgba(255, 118, 20, 0.24)"
            ctx.lineWidth = Math.max(1, s * 0.045)
            ctx.beginPath()
            ctx.ellipse(cx - s * 0.42, cy - s * 0.06, s * 0.84, s * 0.28)
            ctx.stroke()
            ctx.restore()

            // Build 6 orbiting Blaze rods with 3D depth (z = sin(angle))
            var rods = []
            var rodCount = 6
            for (var i = 0; i < rodCount; ++i) {
                var ang = phase + (i * Math.PI * 2.0 / rodCount)
                var z = Math.sin(ang)
                var rx = Math.cos(ang) * (s * 0.37)
                var ry = z * (s * 0.13) + Math.sin(phase * 2.0 + i * 1.1) * (s * 0.03)
                rods.push({ x: cx + rx, y: cy + ry, z: z })
            }
            rods.sort(function(a, b) { return a.z - b.z })

            function drawRod(r) {
                var depthScale = 0.78 + (r.z + 1.0) * 0.17
                var rw = Math.max(2, Math.round(s * 0.095 * depthScale))
                var rh = Math.max(5, Math.round(s * 0.36 * depthScale))
                var x0 = Math.round(r.x - rw * 0.5)
                var y0 = Math.round(r.y - rh * 0.35)

                ctx.globalAlpha = 0.62 + (r.z + 1.0) * 0.19
                // Dark crisp pixel outline
                ctx.fillStyle = "#080605"
                ctx.fillRect(x0 - 1, y0 - 1, rw + 2, rh + 2)

                // Stepped 3-band molten Blaze rod gradient
                var b1 = Math.max(1, Math.round(rh * 0.32))
                var b2 = Math.max(1, Math.round(rh * 0.34))
                ctx.fillStyle = "#FFE858"
                ctx.fillRect(x0, y0, rw, b1)
                ctx.fillStyle = "#FF8B17"
                ctx.fillRect(x0, y0 + b1, rw, b2)
                ctx.fillStyle = "#C93D00"
                ctx.fillRect(x0, y0 + b1 + b2, rw, rh - b1 - b2)
                ctx.globalAlpha = 1.0
            }

            // 1. Draw back rods (behind Blaze head)
            for (var b = 0; b < rods.length; ++b) {
                if (rods[b].z < 0) drawRod(rods[b])
            }

            // 2. Draw floating voxel Blaze head
            var bob = Math.sin(phase * 2.0) * (s * 0.035)
            var hs = Math.max(6, Math.round(s * 0.34))
            var hx = Math.round(cx - hs * 0.5)
            var hy = Math.round(cy - hs * 0.68 + bob)

            // Subtle warm halo behind head
            ctx.fillStyle = "rgba(255, 130, 20, 0.20)"
            ctx.fillRect(hx - 2, hy - 2, hs + 4, hs + 4)

            // Crisp outer frame
            ctx.fillStyle = "#080605"
            ctx.fillRect(hx - 1, hy - 1, hs + 2, hs + 2)

            // Stepped voxel Blaze head shading
            var topH = Math.max(2, Math.round(hs * 0.34))
            var midH = Math.max(2, Math.round(hs * 0.34))
            ctx.fillStyle = "#FFE655"
            ctx.fillRect(hx, hy, hs, topH)
            ctx.fillStyle = "#F58612"
            ctx.fillRect(hx, hy + topH, hs, midH)
            ctx.fillStyle = "#BD3B00"
            ctx.fillRect(hx, hy + topH + midH, hs, hs - topH - midH)

            // Glowing voxel eyes
            var ew = Math.max(2, Math.round(hs * 0.24))
            var eh = Math.max(2, Math.round(hs * 0.19))
            var ey = hy + Math.round(hs * 0.45)
            var exL = hx + Math.round(hs * 0.16)
            var exR = hx + hs - Math.round(hs * 0.16) - ew
            ctx.fillStyle = "#FFFCE2"
            ctx.fillRect(exL, ey, ew, eh)
            ctx.fillRect(exR, ey, ew, eh)

            // 3. Draw front rods (passing in front of Blaze head)
            for (var f = 0; f < rods.length; ++f) {
                if (rods[f].z >= 0) drawRod(rods[f])
            }

            // 4. Tiny rising pixel ember sparks
            var sparkSize = Math.max(1.5, Math.round(s * 0.06))
            for (var sp = 0; sp < 3; ++sp) {
                var t = ((phase / (Math.PI * 2.0)) + sp * 0.33) % 1.0
                var sx = cx + Math.sin(sp * 2.4 + phase) * (s * 0.28)
                var sy = (cy + s * 0.18) - t * (s * 0.62)
                ctx.globalAlpha = Math.sin(t * Math.PI) * 0.85
                ctx.fillStyle = sp === 0 ? "#FFE858" : "#FF7A14"
                ctx.fillRect(Math.round(sx), Math.round(sy), sparkSize, sparkSize)
            }
            ctx.globalAlpha = 1.0
        }
    }
}
