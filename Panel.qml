import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Contrôle des ventilateurs des portables MSI pilotés par msi-ec. Lectures et écritures
// passent directement par sysfs (/sys/devices/platform/msi-ec) : l'écriture est permise
// aux membres du groupe msi-ec par une règle udev du correctif 1 de msi-gs76-linux.
Panel {
  id: root
  moduleName: "swald.fans"
  ipcTarget: "swald.fans"

  property string writeMessage: ""
  property string dgpuAddr: ""
  property bool dgpuChecked: false
  property bool hwmonStale: false
  property int hwmonIdleTicks: 0
  property var history: []
  property int rpmPeak: 0
  property string hwmonDir: ""

  readonly property string ecDir: "/sys/devices/platform/msi-ec"
  readonly property string statePath: Quickshell.env("HOME") + "/.local/state/swald.fans"
  readonly property var feat: Model.features({
    hwmon: hwmonDir, fan1: fan1File.value, fan3: fan3File.value
  })
  // NaN = lecture ratée (fichier vide ou disparu, -ENODATA, -EIO) : affiché « — », jamais 0.
  readonly property real cpuTemp: Model.num(cpuTempFile.value)
  readonly property real cpuSpeed: Model.num(cpuSpeedFile.value)
  readonly property real gpuTemp: Model.num(gpuTempFile.value)
  readonly property real gpuSpeed: Model.num(gpuSpeedFile.value)
  readonly property real cpuRpm: Model.num(fan1File.value)
  readonly property real gpuRpm: Model.num(fan2File.value)
  readonly property real auxRpm: Model.num(fan3File.value)
  readonly property string gpuState: Model.gpuState(gpuTempFile.value, gpuRuntimeFile.value,
    dgpuChecked ? dgpuAddr : undefined)
  // Statut lu dans sysfs ; les listes available_* (une valeur par ligne) deviennent des
  // chaînes séparées par des espaces, comme l'attend Model.validAction.
  readonly property var status: ({
    fan_mode: fanModeFile.value.trim(),
    fan_modes: spaced(fanModesFile.value),
    shift_mode: shiftModeFile.value.trim(),
    shift_modes: spaced(shiftModesFile.value),
    cooler_boost: boostFile.value.trim()
  })
  readonly property bool available: fanModeFile.value.trim() !== ""
  readonly property bool boosting: status.cooler_boost === "on"

  function words(value) {
    var text = String(value || "").trim()
    return text === "" ? [] : text.split(/\s+/)
  }

  function spaced(value) {
    return words(value).join(" ")
  }

  function refresh() {
    [fanModeFile, shiftModeFile, boostFile].forEach(function(f) { f.reload() })
    refreshStatic()
  }

  // Fichiers qui ne changent pas tout seuls : les listes de modes. Relus au démarrage, à
  // l'ouverture du panneau et après une action.
  function refreshStatic() {
    [fanModesFile, shiftModesFile].forEach(function(f) { f.reload() })
  }

  // Cherche de nouveau le hwmon de msi-ec (au plus un lancement par tick d'échantillonnage).
  function findHwmon() {
    if (!hwmonProc.running) hwmonProc.running = true
  }

  // Relit les fichiers sysfs qui changent, puis enregistre un échantillon d'historique.
  property int sampleTick: 0
  function sample() {
    var files = [cpuTempFile, cpuSpeedFile, gpuTempFile, gpuSpeedFile, gpuRuntimeFile,
                 fanModeFile, shiftModeFile, boostFile,
                 fan1File, fan2File, fan3File]
    files.forEach(function(f) { if (f.path !== "") f.reload() })
    if (Model.staticDue(++sampleTick, opened, fanModesFile.value !== "")) refreshStatic()
    if (available) {
      if (hwmonDir !== "" && hwmonStale) {
        // Lecture de fan1_input ratée : le hwmon a pu changer de numéro (rechargement du pilote).
        hwmonStale = false
        findHwmon()
      } else if (hwmonDir === "" && ++hwmonIdleTicks >= 5) {
        hwmonIdleTicks = 0
        findHwmon()
      }
    }
    if (!feat.rpm) return
    var s = { t: Date.now(), cpuTemp: cpuTemp, cpuRpm: cpuRpm }
    if (!Model.validSample(s)) return
    history = Model.pushSample(history, s, 300)
    var peak = Model.filterPeak(history, rpmPeak)
    if (peak !== rpmPeak) {
      rpmPeak = peak
      peakFile.setText(String(rpmPeak) + "\n")
    }
  }

  function apply(attr, value) {
    if (actionProc.running) return
    if (!Model.validAction(attr, value, status)) return
    actionExit = -1
    actionErr = null
    // Chemin et valeur passés en arguments ($1, $2), jamais interpolés dans le script.
    actionProc.command = ["sh", "-c", "printf '%s' \"$2\" > \"$1\"", "sh", ecDir + "/" + attr, value]
    actionProc.running = true
  }

  // Le code de sortie et la sortie d'erreur arrivent séparément : on conclut quand on a les deux.
  property int actionExit: -1
  property var actionErr: null
  function finishAction() {
    if (actionExit < 0 || actionErr === null) return
    writeMessage = Model.writeError(actionExit, actionErr)
    actionExit = -1
    actionErr = null
    refresh()
  }

  Component.onCompleted: refresh()

  onOpenedChanged: {
    if (opened) {
      refresh()
      contenu.reinitialiser()
    }
  }

  visible: available
  implicitWidth: available ? button.implicitWidth : 0
  implicitHeight: available ? button.implicitHeight : 0

  // GPU dédié : lignes « adresse vendor classe » des périphériques PCI ; vide = aucun.
  Process {
    id: dgpuProc
    running: true
    command: ["sh", "-c", "for d in /sys/bus/pci/devices/*; do [ -r \"$d/vendor\" ] && [ -r \"$d/class\" ] || continue; printf '%s %s %s\\n' \"${d##*/}\" \"$(cat \"$d/vendor\")\" \"$(cat \"$d/class\")\"; done"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.dgpuAddr = Model.findDgpu(text.split("\n"))
        root.dgpuChecked = true
      }
    }
  }

  // Capteur des tr/min : le hwmon de msi-ec s'il en a un, sinon celui du pilote
  // msi-wmi-platform du noyau (fan1 à fan3).
  Process {
    id: hwmonProc
    running: true
    command: ["sh", "-c", "mkdir -p \"$1\"; for n in msi_ec msi_wmi_platform; do h=$(grep -lx \"$n\" /sys/class/hwmon/hwmon*/name | head -n1); [ -n \"$h\" ] && dirname \"$h\" && break; done", "sh", root.statePath]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.hwmonDir = text.trim() }
  }

  component SysFile: FileView {
    property string value: ""
    blockLoading: true
    printErrors: false
    onLoaded: value = text()
    signal failed()
    onLoadFailed: { value = ""; failed() }
  }

  SysFile { id: cpuTempFile; path: root.ecDir + "/cpu/realtime_temperature" }
  SysFile { id: cpuSpeedFile; path: root.ecDir + "/cpu/realtime_fan_speed" }
  SysFile { id: gpuTempFile; path: root.ecDir + "/gpu/realtime_temperature" }
  SysFile { id: gpuSpeedFile; path: root.ecDir + "/gpu/realtime_fan_speed" }
  SysFile {
    id: gpuRuntimeFile
    path: root.dgpuAddr === "" ? "" : "/sys/bus/pci/devices/" + root.dgpuAddr + "/power/runtime_status"
  }
  SysFile { id: fanModeFile; path: root.ecDir + "/fan_mode" }
  SysFile { id: fanModesFile; path: root.ecDir + "/available_fan_modes" }
  SysFile { id: shiftModeFile; path: root.ecDir + "/shift_mode" }
  SysFile { id: shiftModesFile; path: root.ecDir + "/available_shift_modes" }
  SysFile { id: boostFile; path: root.ecDir + "/cooler_boost" }
  SysFile { id: fan1File; path: root.hwmonDir === "" ? "" : root.hwmonDir + "/fan1_input"; onFailed: root.hwmonStale = true }
  SysFile { id: fan2File; path: root.hwmonDir === "" ? "" : root.hwmonDir + "/fan2_input" }
  SysFile { id: fan3File; path: root.hwmonDir === "" ? "" : root.hwmonDir + "/fan3_input" }

  FileView {
    id: peakFile
    path: root.statePath + "/rpm-peak"
    printErrors: false
    atomicWrites: true
    onLoaded: root.rpmPeak = Math.max(root.rpmPeak, Number(text().trim()) || 0)
  }

  Process {
    id: actionProc
    // Messages d'erreur de sh en anglais, pour que Model.writeError les reconnaisse.
    environment: ({ LC_ALL: "C", LANG: "C" })
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { root.actionErr = text; root.finishAction() }
    }
    onExited: function(exitCode, exitStatus) { root.actionExit = exitCode; root.finishAction() }
  }

  // Chaque octet lu coûte ~1,4 ms à l'EC : toutes les 2 s on ne relit que températures, vitesses,
  // tachymètres et modes.
  // L'historique est donc déjà rempli à l'ouverture du panneau.
  Timer { interval: 2000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.sample() }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰈐"
    tooltipText: root.feat.rpm && isFinite(root.cpuTemp) ? Model.tooltip(root.cpuTemp, root.cpuRpm) : ""
    onPressed: function(b) {
      if (b === Qt.RightButton) root.apply("cooler_boost", root.boosting ? "off" : "on")
      else root.toggle()
    }

    // Icône fixe : la faire tourner ici redessinait la barre en continu (5 à 7 W sur batterie,
    // et plus de mise en veille de l'écran). La rotation est dans le panneau ouvert.
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened && root.available
    focusTarget: contenu.capteur
    contentWidth: panel.fittedContentWidth(Style.space(432))
    contentHeight: panel.fittedContentHeight(contenu.implicitHeight)

    Contenu {
      id: contenu
      anchors.fill: parent
      actif: root.opened
      mesures: ({
        cpuTemp: root.cpuTemp, cpuSpeed: root.cpuSpeed, cpuRpm: root.cpuRpm,
        gpuTemp: root.gpuTemp, gpuSpeed: root.gpuSpeed, gpuRpm: root.gpuRpm, gpuState: root.gpuState,
        auxRpm: root.auxRpm, rpm: root.feat.rpm, aux: root.feat.aux
      })
      history: root.history
      rpmPeak: root.rpmPeak
      status: root.status
      message: root.writeMessage
      onAppliquer: function(attr, value) { root.apply(attr, value) }
      onFermer: root.close()
      onTab: function(direction) { root.switchPanel(direction) }
    }
  }
}
