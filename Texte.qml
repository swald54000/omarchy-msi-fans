import QtQuick
import qs.Commons
import qs.Commons as Commons

// Texte du panneau : toujours du texte brut, dans une police faite pour les phrases.
Text {
  textFormat: Text.PlainText
  color: Commons.Color.popups.text
  font.family: "Adwaita Sans"
  font.pixelSize: Style.font.subtitle
}
