#!/usr/bin/env bash
# Dessine le panneau hors écran, avec des mesures fictives, sans toucher à la barre ni aux ventilateurs.
# Usage : apercu.sh repos|travail|jeu|boost|sans-tr|illisible|essais [sortie.png] [hauteur]
# « essais » clique et tape au clavier, puis affiche ce que le panneau demande d'écrire.
set -euo pipefail
ici="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cas="${1:-travail}" sortie="${2:-apercu.png}" hauteur="${3:-0}"
case "$cas" in repos|travail|jeu|boost|sans-tr|illisible|essais) ;; *) echo "Situation inconnue : $cas" >&2; exit 64 ;; esac
: "${OMARCHY_PATH:=$HOME/.local/share/omarchy}"
[ -d "$OMARCHY_PATH/shell" ] || OMARCHY_PATH="$HOME/omarchy"
travail="$(mktemp -d)"; trap 'rm -rf "$travail"' EXIT
mkdir "$travail/config"
for e in "$OMARCHY_PATH"/shell/*; do [ "$(basename "$e")" = shell.qml ] || ln -s "$e" "$travail/config/"; done
ln -s "$ici" "$travail/config/fans"
cat >"$travail/config/shell.qml" <<QML
import QtQuick
import QtTest
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "fans"
ShellRoot {
  id: r
  property string cas: "$cas"
  property int n: 0
  property var recu: []
  property var etats: ({
    repos: { cpuTemp: 46, cpuSpeed: 30, cpuRpm: 1480, gpuTemp: 0, gpuSpeed: 0, gpuRpm: 0, gpuState: "veille", auxRpm: 0, rpm: true, aux: true },
    travail: { cpuTemp: 63, cpuSpeed: 52, cpuRpm: 2640, gpuTemp: 51, gpuSpeed: 35, gpuRpm: 1750, gpuState: "actif", auxRpm: 1520, rpm: true, aux: true },
    jeu: { cpuTemp: 92, cpuSpeed: 86, cpuRpm: 4480, gpuTemp: 81, gpuSpeed: 82, gpuRpm: 4260, gpuState: "actif", auxRpm: 3900, rpm: true, aux: true },
    boost: { cpuTemp: 71, cpuSpeed: 150, cpuRpm: 5900, gpuTemp: 66, gpuSpeed: 150, gpuRpm: 5800, gpuState: "actif", auxRpm: 5200, rpm: true, aux: true },
    "sans-tr": { cpuTemp: 58, cpuSpeed: 40, cpuRpm: NaN, gpuTemp: NaN, gpuSpeed: NaN, gpuRpm: NaN, gpuState: "absent", auxRpm: NaN, rpm: false, aux: false },
    illisible: { cpuTemp: NaN, cpuSpeed: NaN, cpuRpm: NaN, gpuTemp: NaN, gpuSpeed: NaN, gpuRpm: NaN, gpuState: "inconnu", auxRpm: NaN, rpm: true, aux: true }
  })
  property var m: etats[cas] || etats.travail
  property var h: {
    var l = []
    if (isFinite(m.cpuRpm)) for (var i = 0; i < 300; i++) {
      var k = i / 299, b = Math.sin(i * .11) * 2 + Math.sin(i * .34)
      var f = k < .35 ? .72 : k < .55 ? .72 + (k - .35) * 1.4 : 1
      l.push({ t: i * 2000, cpuTemp: i === 299 ? m.cpuTemp : Math.round(m.cpuTemp * f + b), cpuRpm: Math.round(m.cpuRpm * f * f + b * 18) })
    }
    return l
  }
  property var s: ({ fan_mode: "auto", fan_modes: "auto silent advanced", shift_mode: "comfort", shift_modes: "eco comfort turbo", cooler_boost: cas === "boost" ? "on" : "off" })
  function enfant(i, nom) { if (i.objectName === nom) return i; for (var k = 0; k < i.children.length; k++) { var x = enfant(i.children[k], nom); if (x) return x } return null }
  function clic(nom) { var i = enfant(c, nom); ev.mouseClick(i, i.width / 2, i.height / 2, Qt.LeftButton, Qt.NoModifier, -1) }
  function touche(k) { ev.keyClick(k, Qt.NoModifier, -1) }
  TestEvent { id: ev }
  FloatingWindow {
    implicitWidth: fond.width; implicitHeight: fond.height
    Rectangle {
      id: fond
      width: c.implicitWidth + Style.space(32)
      height: ($hauteur > 0 ? $hauteur : c.implicitHeight) + Style.space(32)
      color: Commons.Color.popups.background
      Contenu {
        id: c
        x: Style.space(16); y: Style.space(16)
        width: implicitWidth; height: parent.height - Style.space(32)
        mesures: r.m; history: r.h; rpmPeak: 6000; status: r.s
        message: r.cas === "illisible" ? "droits insuffisants : reconnectez-vous après l'installation du correctif 1" : ""
        onAppliquer: function(a, v) { var t = Object.assign({}, r.s); t[a] = v; r.s = t; r.recu.push(a + "=" + v) }
        onFermer: r.recu.push("fermer")
      }
    }
  }
  property var pas: [
    function() { fond.Window.window.requestActivate(); c.reinitialiser(); c.capteur.forceActiveFocus() },
    function() { clic("fan_mode:silent") }, function() { clic("cooler_boost") }, function() { clic("cooler_boost") },
    function() { clic("shift_mode:turbo") }, function() { touche(Qt.Key_Right) }, function() { touche(Qt.Key_Return) },
    function() { touche(Qt.Key_Left) }, function() { touche(Qt.Key_Left) }, function() { touche(Qt.Key_Return) }, function() { touche(Qt.Key_Escape) },
    function() { console.log("APERCU " + r.recu.join(" ")); Qt.quit() } ]
  Timer {
    interval: r.cas === "essais" ? 200 : 700; running: true; repeat: true
    onTriggered: {
      if (r.cas === "essais") { r.pas[r.n++](); return }
      if (r.n++ === 1) fond.grabToImage(function(i) { i.saveToFile("$travail/a.png"); console.log("APERCU " + fond.width + "x" + fond.height); Qt.quit() })
    }
  }
}
QML
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= timeout 25 quickshell -p "$travail/config" --no-color >"$travail/journal" 2>&1 </dev/null || true
grep -E "WARN|ERROR" "$travail/journal" | grep -E "fans|shell.qml" | sort -u | head -20 || true
if [ "$cas" = essais ]; then
  attendu="APERCU fan_mode=silent cooler_boost=on cooler_boost=off shift_mode=turbo fan_mode=auto shift_mode=comfort fermer"
  obtenu="$(grep -o 'APERCU .*' "$travail/journal" || true)"; echo "$obtenu"
  [ "$obtenu" = "$attendu" ] || { echo "ÉCHEC, attendu : $attendu" >&2; exit 1; }
elif [ -s "$travail/a.png" ]; then cp "$travail/a.png" "$sortie"; grep -o "APERCU .*" "$travail/journal"
else echo "Le panneau ne s'est pas dessiné." >&2; tail -n 12 "$travail/journal" >&2; exit 1; fi
