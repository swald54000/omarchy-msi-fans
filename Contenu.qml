import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Contenu du panneau : bandeau (température, éoliennes), mesures, historique, modes. Ne lit aucun
// fichier et n'écrit rien : il reçoit les mesures et demande une écriture par le signal appliquer.
Item {
  id: contenu

  property bool actif: true          // panneau ouvert : sinon rien ne tourne
  property var mesures: ({})
  property var history: []
  property int rpmPeak: 0
  property var status: ({})
  property string message: ""

  signal appliquer(string attr, string value)
  signal fermer()
  signal tab(int direction)

  readonly property alias capteur: capteur
  readonly property var fanModes: mots(status.fan_modes)
  readonly property var shiftModes: mots(status.shift_modes)
  readonly property bool boosting: status.cooler_boost === "on"
  readonly property var etendue: Model.historyRange(history, 600000)
  readonly property color bleu: "#83b4ff"

  property int cursorIndex: 0
  property bool cursorActive: false

  // Chaque bouton sélectionnable, dans l'ordre du panneau, pour la navigation au clavier.
  readonly property var actions: fanModes.map(function(m) { return { attr: "fan_mode", value: m } })
    .concat([{ attr: "cooler_boost", value: boosting ? "off" : "on" }],
            shiftModes.map(function(m) { return { attr: "shift_mode", value: m } }))

  readonly property var libelles: ({ auto: "Auto", silent: "Silencieux", advanced: "Avancé",
                                     turbo: "Turbo", comfort: "Confort", eco: "Éco" })
  readonly property var icones: ({ auto: "󰁨", silent: "󰖔", advanced: "󰒓", turbo: "󱐋", comfort: "󰾅", eco: "󰌪" })

  function mots(v) { var t = String(v || "").trim(); return t === "" ? [] : t.split(/\s+/) }
  function teinte(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function couleurTemp(t) {
    return { "tres-elevee": Commons.Color.urgent, "elevee": Commons.Color.warning, "normale": Commons.Color.accent }[Model.tempLevel(t)]
      || teinte(Commons.Color.popups.text, 0.74)
  }
  function indexDe(attr, value) {
    return actions.findIndex(function(a) { return a.attr === attr && (attr === "cooler_boost" || a.value === value) })
  }
  function reinitialiser() {
    cursorActive = false
    cursorIndex = Math.max(0, indexDe("fan_mode", status.fan_mode))
    zone.contentY = 0
  }
  function survoler(i) { cursorActive = true; cursorIndex = i }

  implicitWidth: Style.space(400)
  implicitHeight: colonne.implicitHeight

  PanelKeyCatcher {
    id: capteur
    anchors.fill: parent
    onMoveRequested: function(dx, dy) {
      if (!contenu.cursorActive) { contenu.cursorActive = true; return }
      var n = contenu.actions.length
      contenu.cursorIndex = (contenu.cursorIndex + (dx !== 0 ? dx : dy) + n) % n
    }
    onActivateRequested: {
      var a = contenu.cursorActive ? contenu.actions[contenu.cursorIndex] : null
      if (a) contenu.appliquer(a.attr, a.value)
    }
    onCloseRequested: contenu.fermer()
    onTabRequested: function(direction) { contenu.tab(direction) }

    Flickable {
      id: zone
      anchors.fill: parent
      contentWidth: width
      contentHeight: colonne.implicitHeight
      clip: true
      interactive: contentHeight > height
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: colonne
        width: zone.width
        spacing: Style.space(14)

        // ---------- Bandeau ----------
        Rectangle {
          id: bandeau
          width: parent.width
          height: Style.space(132)
          radius: Style.space(12)
          color: "#0e2032"

          Image {
            anchors.fill: parent
            source: Qt.resolvedUrl("Eoliennes.svg")
            sourceSize: Qt.size(Math.round(width * 2), Math.round(height * 2))
          }
          Pales { axeX: 0.63; axeY: 78 / 132; taille: 52; depart: 40; opacity: 0.72 }
          Pales { axeX: 0.8275; axeY: 58 / 132; taille: 106; depart: 15 }

          Column {
            x: Style.space(16)
            anchors.verticalCenter: parent.verticalCenter
            Row {
              spacing: Style.space(3)
              Texte {
                id: degres
                text: isFinite(contenu.mesures.cpuTemp) ? contenu.mesures.cpuTemp : "—"
                color: "#f2fbff"
                font.pixelSize: Style.fontPx(3.5)
                font.weight: Font.Bold
                font.letterSpacing: -1.5
                font.features: ({ "tnum": 1 })
              }
              Texte {
                visible: isFinite(contenu.mesures.cpuTemp)
                anchors.baseline: degres.baseline
                text: "°C"
                color: "#c5e1ee"
                font.pixelSize: Style.fontPx(1.8)
                font.weight: Font.DemiBold
              }
            }
            Texte { text: Model.tempLabel(contenu.mesures.cpuTemp); color: "#c5e1ee" }
            Texte {
              color: "#c5e1ee"
              text: contenu.boosting ? "Cooler Boost activé"
                : isFinite(contenu.mesures.cpuSpeed) ? "Ventilateur à " + contenu.mesures.cpuSpeed + " %" : "Vitesse inconnue"
            }
          }
        }

        // ---------- Mesures ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          Row {
            width: parent.width
            spacing: Style.space(8)
            Mesure {
              titre: "Processeur"
              valeur: Model.formatTemp(contenu.mesures.cpuTemp)
              encre: contenu.couleurTemp(contenu.mesures.cpuTemp)
              part: contenu.mesures.cpuSpeed
              detail: Model.fanText(contenu.mesures.cpuRpm, contenu.mesures.cpuSpeed, contenu.mesures.rpm)
            }
            Mesure {
              readonly property string etatGpu: contenu.mesures.gpuState || "inconnu"
              readonly property bool eveillee: etatGpu !== "veille" && etatGpu !== "absent"
              titre: "Carte graphique"
              valeur: eveillee ? Model.formatTemp(contenu.mesures.gpuTemp) : etatGpu === "absent" ? "absente" : "veille"
              encre: contenu.couleurTemp(eveillee ? contenu.mesures.gpuTemp : NaN)
              part: eveillee ? contenu.mesures.gpuSpeed : 0
              detail: eveillee ? Model.fanText(contenu.mesures.gpuRpm, contenu.mesures.gpuSpeed, contenu.mesures.rpm)
                : etatGpu === "absent" ? "Pas de carte NVIDIA" : Model.fanText(contenu.mesures.gpuRpm, contenu.mesures.gpuSpeed, contenu.mesures.rpm)
            }
          }
          Rectangle {
            visible: !!contenu.mesures.aux
            width: parent.width
            height: auxTitre.implicitHeight + Style.space(18)
            radius: Style.space(11)
            color: contenu.teinte(Commons.Color.accent, 0.05)
            Texte { id: auxTitre; x: Style.space(12); anchors.verticalCenter: parent.verticalCenter; text: "Ventilateur auxiliaire" }
            Texte {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              font.features: ({ "tnum": 1 })
              text: Model.formatRpm(contenu.mesures.auxRpm)
            }
          }
        }

        // ---------- Historique ----------
        Column {
          visible: !!contenu.mesures.rpm
          width: parent.width
          spacing: Style.space(6)
          Item {
            width: parent.width
            height: titreHistorique.implicitHeight
            Titre { id: titreHistorique; text: "10 dernières minutes" }
            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)
              visible: contenu.etendue.temp !== ""
              Rectangle { width: Style.space(10); height: Style.space(3); radius: height / 2; color: Commons.Color.accent; anchors.verticalCenter: parent.verticalCenter }
              Texte { text: contenu.etendue.temp; font.pixelSize: Style.font.bodySmall; opacity: 0.78 }
              Item { width: Style.space(4); height: 1 }
              Rectangle { width: Style.space(8); height: Style.space(8); radius: Style.space(2); color: contenu.bleu; anchors.verticalCenter: parent.verticalCenter }
              Texte { text: contenu.etendue.rpm; font.pixelSize: Style.font.bodySmall; opacity: 0.78 }
            }
          }
          HistoryChart {
            width: parent.width
            history: contenu.history
            rpmScale: Model.rpmScale(contenu.rpmPeak, contenu.history)
            ligne: Commons.Color.accent
            aire: contenu.bleu
          }
        }

        // ---------- Commandes ----------
        Modes { titre: "Ventilateurs"; attr: "fan_mode"; modes: contenu.fanModes; courant: contenu.status.fan_mode || "" }

        Rectangle {
          id: boost
          objectName: "cooler_boost"
          readonly property int place: contenu.indexDe("cooler_boost", "")
          readonly property bool choisi: contenu.cursorActive && contenu.cursorIndex === place
          width: parent.width
          height: texteBoost.implicitHeight + Style.space(20)
          radius: Style.space(11)
          color: contenu.teinte(Commons.Color.accent, appui.pressed ? 0.24 : contenu.boosting ? 0.16 : survol.hovered ? 0.11 : 0.05)
          border.width: 1
          border.color: choisi ? contenu.teinte(Commons.Color.accent, 0.6) : "transparent"
          Behavior on color { ColorAnimation { duration: Style.duration(130) } }
          Accessible.role: Accessible.CheckBox
          Accessible.name: "Cooler Boost"
          Accessible.checked: contenu.boosting
          Accessible.onPressAction: contenu.appliquer("cooler_boost", contenu.boosting ? "off" : "on")

          Texte {
            id: glypheBoost
            x: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            font.family: Style.font.family
            font.pixelSize: Style.font.display
            color: Commons.Color.accent
            text: "󰈐"
          }
          Column {
            id: texteBoost
            x: Style.space(50)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(1)
            Texte { text: "Cooler Boost"; font.pixelSize: Style.font.title; font.weight: Font.DemiBold }
            Texte { text: contenu.boosting ? "Ventilateurs à pleine vitesse" : "Souffler à pleine vitesse"; opacity: 0.75; font.pixelSize: Style.font.body }
          }
          Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(40)
            height: Style.space(22)
            radius: height / 2
            color: contenu.boosting ? Commons.Color.accent : contenu.teinte(Commons.Color.popups.text, 0.2)
            Behavior on color { ColorAnimation { duration: Style.duration(150) } }
            Rectangle {
              y: Style.space(3)
              x: contenu.boosting ? parent.width - width - Style.space(3) : Style.space(3)
              width: parent.height - Style.space(6)
              height: width
              radius: width / 2
              color: contenu.boosting ? Commons.Color.popups.background : Commons.Color.popups.text
              Behavior on x { NumberAnimation { duration: Style.duration(150) } }
            }
          }
          HoverHandler { id: survol; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) contenu.survoler(boost.place) }
          TapHandler { id: appui; onTapped: contenu.appliquer("cooler_boost", contenu.boosting ? "off" : "on") }
        }

        Modes { titre: "Performance"; attr: "shift_mode"; modes: contenu.shiftModes; courant: contenu.status.shift_mode || "" }

        Texte {
          visible: contenu.message !== ""
          width: parent.width
          wrapMode: Text.Wrap
          color: Commons.Color.urgent
          text: contenu.message
        }

        Column {
          width: parent.width
          spacing: Style.space(10)
          PanelSeparator { foreground: Commons.Color.popups.text }
          Texte { text: "← → choisir · Entrée appliquer"; opacity: 0.75; font.pixelSize: Style.font.bodySmall }
        }
      }
    }
  }

  component Titre: Texte {
    font.pixelSize: Style.font.title
    font.weight: Font.Bold
  }

  // Pales d'une éolienne, centrées sur son mât ; elles suivent les tr/min réels du ventilateur CPU.
  component Pales: Image {
    id: pales
    property real axeX
    property real axeY
    property real taille
    property real depart
    readonly property int tour: contenu.boosting && !(contenu.mesures.cpuRpm > 0) ? 1500 : Model.turbineDuration(contenu.mesures.cpuRpm)
    width: Style.space(taille)
    height: width
    x: parent.width * axeX - width / 2
    y: parent.height * axeY - height / 2
    source: Qt.resolvedUrl("Pales.svg")
    sourceSize: Qt.size(Math.round(width * 2), Math.round(width * 2))
    smooth: true
    rotation: depart
    RotationAnimator on rotation {
      running: contenu.actif && pales.tour > 0 && !Style.reduceMotion
      from: pales.depart
      to: pales.depart + 360
      duration: Math.max(1, pales.tour)
      loops: Animation.Infinite
    }
  }

  component Mesure: Rectangle {
    id: mesure
    property string titre
    property string valeur
    property color encre
    property real part: 0
    property string detail
    width: (parent.width - parent.spacing) / 2
    height: lignes.implicitHeight + Style.space(22)
    radius: Style.space(11)
    color: contenu.teinte(Commons.Color.accent, 0.05)
    Column {
      id: lignes
      x: Style.space(12)
      y: Style.space(11)
      width: parent.width - Style.space(24)
      spacing: Style.space(8)
      Item {
        width: parent.width
        height: nom.implicitHeight
        Texte {
          id: nom
          width: parent.width - chiffre.width - Style.space(6)
          elide: Text.ElideRight
          font.pixelSize: Style.font.title
          font.weight: Font.DemiBold
          text: mesure.titre
        }
        Texte {
          id: chiffre
          anchors.right: parent.right
          anchors.baseline: nom.baseline
          color: mesure.encre
          font.weight: Font.DemiBold
          font.features: ({ "tnum": 1 })
          text: mesure.valeur
        }
      }
      Rectangle {
        width: parent.width
        height: Style.space(4)
        radius: height / 2
        color: contenu.teinte(Commons.Color.popups.text, 0.1)
        Rectangle {
          width: parent.width * Math.max(0, Math.min(100, mesure.part || 0)) / 100
          height: parent.height
          radius: height / 2
          color: mesure.encre
          Behavior on width { NumberAnimation { duration: Style.duration(400); easing.type: Easing.OutCubic } }
        }
      }
      Texte {
        width: parent.width
        elide: Text.ElideRight
        opacity: 0.75
        font.pixelSize: Style.font.body
        font.features: ({ "tnum": 1 })
        text: mesure.detail
      }
    }
  }

  component Modes: Column {
    id: section
    property string titre
    property string attr
    property var modes: []
    property string courant
    visible: modes.length > 0
    width: parent.width
    spacing: Style.space(8)
    Titre { text: section.titre }
    Rectangle {
      width: parent.width
      height: Style.space(42)
      radius: Style.space(11)
      color: contenu.teinte(Commons.Color.popups.text, 0.05)
      Row {
        id: rangee
        anchors.fill: parent
        anchors.margins: Style.space(3)
        spacing: Style.space(3)
        Repeater {
          model: section.modes
          Rectangle {
            id: choix
            required property string modelData
            objectName: section.attr + ":" + modelData
            readonly property bool retenu: section.courant === modelData
            readonly property int place: contenu.indexDe(section.attr, modelData)
            readonly property color encre: retenu ? Commons.Color.accent : Commons.Color.popups.text
            width: (rangee.width - rangee.spacing * (section.modes.length - 1)) / section.modes.length
            height: rangee.height
            radius: Style.space(9)
            color: contenu.teinte(encre, appuiChoix.pressed ? 0.24 : retenu ? 0.16 : survolChoix.hovered ? 0.08 : 0)
            border.width: 1
            border.color: contenu.cursorActive && contenu.cursorIndex === place ? contenu.teinte(Commons.Color.accent, 0.6) : "transparent"
            Behavior on color { ColorAnimation { duration: Style.duration(120) } }
            Accessible.role: Accessible.RadioButton
            Accessible.name: libelle.text
            Accessible.checked: retenu
            Accessible.onPressAction: contenu.appliquer(section.attr, modelData)
            Row {
              anchors.centerIn: parent
              spacing: Style.space(7)
              Texte {
                visible: text !== ""
                anchors.verticalCenter: parent.verticalCenter
                font.family: Style.font.family
                font.pixelSize: Style.font.icon
                color: choix.encre
                text: contenu.icones[choix.modelData] || ""
              }
              Texte {
                id: libelle
                anchors.verticalCenter: parent.verticalCenter
                font.weight: Font.DemiBold
                color: choix.encre
                text: contenu.libelles[choix.modelData] || choix.modelData
              }
            }
            HoverHandler { id: survolChoix; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) contenu.survoler(choix.place) }
            TapHandler { id: appuiChoix; onTapped: contenu.appliquer(section.attr, choix.modelData) }
          }
        }
      }
    }
  }
}
