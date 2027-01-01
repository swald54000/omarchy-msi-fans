// Logique pure du widget swald.fans (pas d'accès aux fichiers ni à Qt) : décodage des
// fichiers sysfs de msi-ec (branche gs76), historique tournant, formats d'affichage.
// Testé sous node par tests/Model.test.mjs.

// Nombre lu dans un fichier sysfs ; NaN si la lecture a échoué (texte vide ou invalide).
function num(text) {
  var t = String(text === undefined || text === null ? "" : text).trim()
  return t === "" ? NaN : Number(t)
}

function formatTemp(t) {
  return isFinite(t) ? t + " °C" : "—"
}

// Un échantillon n'entre dans l'historique que si les deux lectures ont réussi.
function validSample(s) {
  return isFinite(s.cpuTemp) && isFinite(s.cpuRpm)
}

function pushSample(history, sample, max) {
  var next = history.slice(Math.max(0, history.length + 1 - max))
  next.push(sample)
  return next
}

// dgpu : adresse PCI du GPU dédié ("" = aucun ; undefined = non précisé).
function gpuState(tempText, runtimeStatus, dgpu) {
  if (dgpu === "") return "absent"
  if (String(runtimeStatus || "").trim() === "suspended") return "veille"
  var t = num(tempText)
  if (!isFinite(t)) return "inconnu"
  return t > 0 ? "actif" : "veille"
}

function groupThousands(n) {
  return String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, " ")
}

function formatRpm(rpm) {
  var n = Number(rpm)
  if (String(rpm).trim() === "" || !isFinite(n)) return "—"
  return n === 0 ? "arrêté" : groupThousands(n) + " tr/min"
}

// files : textes lus ("" si le fichier est absent) ; hwmon = dossier hwmon des tr/min ("" si absent).
function features(files) {
  var present = function(t) { return String(t || "").trim() !== "" }
  return {
    rpm: present(files.hwmon),
    aux: present(files.fan3)
  }
}

// Échelle des tr/min de l'historique : au moins 6000, sinon le plus haut jamais vu.
function rpmScale(peak, history) {
  return Math.max(6000, filterPeak(history, peak))
}

function tooltip(cpuTemp, rpm) {
  return "CPU " + cpuTemp + " °C · " + formatRpm(rpm)
}

// Attributs sysfs de msi-ec que le widget a le droit d'écrire, avec leurs valeurs permises.
// status.fan_modes / status.shift_modes : listes séparées par des espaces (available_*).
function validAction(attr, value, status) {
  var st = status || {}
  var v = String(value === undefined || value === null ? "" : value)
  if (attr === "cooler_boost") return v === "on" || v === "off"
  var list = attr === "fan_mode" ? st.fan_modes : attr === "shift_mode" ? st.shift_modes : null
  if (list === null || list === undefined) return false
  return v !== "" && String(list).trim().split(/\s+/).indexOf(v) !== -1
}

// Message affiché dans le panneau après une écriture ; "" si elle a réussi.
function writeError(exitCode, stderr) {
  if (Number(exitCode) === 0) return ""
  var err = String(stderr || "")
  if (err.indexOf("Permission denied") !== -1 || err.indexOf("Permission non accordée") !== -1)
    return "droits insuffisants : reconnectez-vous après l'installation du correctif 1"
  return "écriture impossible"
}

// Pic de tr/min : maximum de l'historique et du pic mémorisé, en ignorant les valeurs
// supérieures à 3 × la médiane de l'historique (lectures aberrantes du compte-tours).
// Plancher de 8000 tr/min pour la limite : ventilateur à l'arrêt (médiane 0), les
// vitesses réelles ne sont pas écartées.
function filterPeak(history, peak) {
  var vals = (history || []).map(function(s) { return Number(s.cpuRpm) }).filter(function(n) { return isFinite(n) })
  var p = Number(peak)
  if (!isFinite(p)) p = 0
  if (vals.length === 0) return Math.round(p)
  var sorted = vals.slice().sort(function(a, b) { return a - b })
  var mid = sorted.length >> 1
  var median = sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
  var limit = Math.max(3 * median, 8000)
  var best = 0
  vals.concat([p]).forEach(function(n) { if (n <= limit && n > best) best = n })
  return Math.round(best)
}

// Adresse du premier GPU NVIDIA (vendor 0x10de, classe 0x03xxxx : affichage) parmi des
// lignes « adresse vendor classe » (tableau ou texte) ; "" s'il n'y en a pas.
function findDgpu(entries) {
  var lines = Array.isArray(entries) ? entries : String(entries || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var f = String(lines[i]).trim().toLowerCase().split(/\s+/)
    if (f.length >= 3 && f[1] === "0x10de" && /^0x03[0-9a-f]{4}$/.test(f[2])) return f[0]
  }
  return ""
}

// Faut-il relire les fichiers qui ne changent pas tout seuls (listes de modes) ? Chaque octet lu
// coûte ~1,4 ms à l'EC : on ne les relit en continu que panneau ouvert, ou tant qu'ils n'ont
// jamais pu être lus (pilote chargé après le widget).
function staticDue(tick, opened, known) {
  if (!opened && known) return false
  return tick % 5 === 0
}

// Niveau d'une température : limite des processeurs Intel mobiles à 100 °C, donc « élevée » à 20 °C de
// cette limite et « très élevée » à 10 °C. Vide si la lecture a échoué.
var TEMP_ELEVEE = 80
var TEMP_TRES_ELEVEE = 90
function tempLevel(t) {
  if (!isFinite(t)) return ""
  return t >= TEMP_TRES_ELEVEE ? "tres-elevee" : t >= TEMP_ELEVEE ? "elevee" : "normale"
}

function tempLabel(t) {
  return { "normale": "Température normale", "elevee": "Température élevée",
           "tres-elevee": "Température très élevée" }[tempLevel(t)] || "Température inconnue"
}

// « 2 640 tr/min · 52 % » ; seulement ce que le pilote donne.
function fanText(rpm, percent, hasRpm) {
  var p = isFinite(percent) ? percent + " %" : "—"
  if (!hasRpm) return p
  if (!isFinite(rpm)) return p
  return Number(rpm) === 0 ? "Ventilateur arrêté" : formatRpm(rpm) + " · " + p
}

// Étendue de l'historique affiché : { temp: "54 à 63 °C", rpm: "2 640 tr/min max" }, vide sans mesure.
function historyRange(history, windowMs) {
  var h = history || []
  if (h.length === 0) return { temp: "", rpm: "" }
  var now = h[h.length - 1].t
  h = h.filter(function(s) { return now - s.t <= windowMs })
  var temps = h.map(function(s) { return s.cpuTemp })
  var min = Math.min.apply(null, temps), max = Math.max.apply(null, temps)
  return { temp: min === max ? min + " °C" : min + " à " + max + " °C",
           rpm: groupThousands(Math.max.apply(null, h.map(function(s) { return s.cpuRpm }))) + " tr/min max" }
}

// Durée d'un tour d'éolienne (ms), par pas de 250 pour que chaque mesure ne relance pas l'animation ; 0 = arrêt.
function turbineDuration(rpm) {
  return rpm > 0 ? Math.max(1250, Math.min(12000, Math.round(9000000 / rpm / 250) * 250)) : 0
}
