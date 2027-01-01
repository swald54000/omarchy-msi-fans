import QtQuick
import qs.Commons

// Historique des 10 dernières minutes : température CPU (ligne) au-dessus de la vitesse du
// ventilateur CPU (aire, en bas). Les valeurs extrêmes sont écrites dans le titre du graphique.
Canvas {
  id: chart

  property var history: []          // [{ t: ms, cpuTemp: °C, cpuRpm: tr/min }]
  property real rpmScale: 6000
  property color ligne: "cyan"
  property color aire: "blue"

  readonly property real windowMs: 600000
  readonly property real tMin: 20
  readonly property real tMax: 100

  implicitHeight: Style.space(64)
  antialiasing: true

  onHistoryChanged: requestPaint()
  onRpmScaleChanged: requestPaint()
  onLigneChanged: requestPaint()
  onAireChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    if (history.length < 2) return
    var r = Style.space(4), w = width - r, h = height
    var now = history[history.length - 1].t
    var visible = history.filter(function(p) { return now - p.t <= windowMs })
    var x = function(t) { return (1 - (now - t) / windowMs) * w }
    var yTemp = function(c) { return h - r - (Math.max(tMin, Math.min(tMax, c)) - tMin) / (tMax - tMin) * (h - r * 2) }
    var yRpm = function(v) { return h - Math.max(0, Math.min(rpmScale, v)) / rpmScale * h * 0.6 }
    var dernier = visible[visible.length - 1]

    var fond = ctx.createLinearGradient(0, h * 0.4, 0, h)
    fond.addColorStop(0, Qt.rgba(aire.r, aire.g, aire.b, 0.42))
    fond.addColorStop(1, Qt.rgba(aire.r, aire.g, aire.b, 0.05))
    ctx.fillStyle = fond
    ctx.beginPath()
    ctx.moveTo(x(visible[0].t), h)
    visible.forEach(function(p) { ctx.lineTo(x(p.t), yRpm(p.cpuRpm)) })
    ctx.lineTo(x(dernier.t), h)
    ctx.closePath()
    ctx.fill()

    ctx.lineWidth = Style.space(2)
    ctx.lineJoin = "round"
    ctx.lineCap = "round"
    ctx.strokeStyle = ligne
    ctx.beginPath()
    visible.forEach(function(p, i) {
      if (i === 0) ctx.moveTo(x(p.t), yTemp(p.cpuTemp))
      else ctx.lineTo(x(p.t), yTemp(p.cpuTemp))
    })
    ctx.stroke()
    ctx.fillStyle = ligne
    ctx.beginPath()
    ctx.arc(x(dernier.t), yTemp(dernier.cpuTemp), r, 0, Math.PI * 2)
    ctx.fill()
  }
}
