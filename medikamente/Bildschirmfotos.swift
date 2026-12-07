import Foundation

#if DEBUG
/// Nur für die Bildschirmfotos im UI-Test (`ScreenshotTests`): Mit dem
/// Launch-Argument `-MhBildschirmfotos 1` arbeitet der lokale Modus auf einer
/// eigenen, bei jedem Start frisch befüllten Datenbank im temporären Ordner.
/// Die echte Datenbank bleibt unberührt; in Release-Builds fehlt der Teil
/// ganz.
enum Bildschirmfotos {

  static var aktiv: Bool { UserDefaults.standard.bool(forKey: "MhBildschirmfotos") }

  static var datenbankPfad: String {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("medikamenten_bildschirmfotos.db").path
  }

  /// Ansicht „Verlauf“: Zustände, die sich im lokalen Modus sonst nicht
  /// herstellen lassen. Der UI-Test reicht sie über die Umgebung herein:
  /// `MH_VERLAUF_ANTWORT` (erfundene JSON-Antwort nach Vertrag, z. B. der
  /// Leerzustand), `MH_VERLAUF_OHNE_VERBINDUNG` (Antwort als gespeicherter
  /// Stand) und `MH_VERLAUF_FEHLER` (keine Verbindung, nichts gespeichert).
  /// Ohne diese Variablen: nil – die App zeigt ihre Beispieldaten.
  static func verlaufZustand(zeitraum: String) -> VerlaufZustand? {
    guard aktiv else { return nil }
    let umgebung = ProcessInfo.processInfo.environment
    if umgebung["MH_VERLAUF_FEHLER"] != nil {
      return .fehler(VerlaufLader.ohneVerbindung)
    }
    let ohneVerbindung = umgebung["MH_VERLAUF_OHNE_VERBINDUNG"] != nil
    var antwort: VerlaufAntwort?
    if let text = umgebung["MH_VERLAUF_ANTWORT"] {
      antwort = try? VerlaufLeser.lesen(Data(text.utf8))
    } else if ohneVerbindung,
      case .daten(let beispiel, _, _) = VerlaufModell.beispiel(zeitraum: zeitraum)
    {
      antwort = beispiel
    }
    guard let antwort else { return nil }
    // Fester Zeitpunkt, damit die Bilder bei jedem Lauf gleich aussehen.
    let stand = Calendar.current.date(
      from: DateComponents(year: 2026, month: 12, day: 6, hour: 21, minute: 44))
    return .daten(antwort, stand: ohneVerbindung ? stand : nil, beispiel: false)
  }

  /// Erfundene Einträge relativ zu `jetzt` (auf 5 Minuten abgerundet), damit
  /// alle Zeiträume der Statistik etwas zeigen.
  static func testdaten(jetzt: Date = Date()) -> [(medikament: String, zeit: Date)] {
    let basis = Date(timeIntervalSince1970: (jetzt.timeIntervalSince1970 / 300).rounded(.down) * 300)
    let minute: TimeInterval = 60
    let stunde = 60 * minute
    let tag = 24 * stunde
    let eintraege: [(String, TimeInterval)] = [
      ("Paracetamol 500 mg", 24 * tag + 3 * stunde),
      ("Zahngel", 15 * tag + 2 * stunde),
      ("Ibuprofen 400 mg", 9 * tag + 5 * stunde),
      ("Vitamin D", 6 * tag),
      ("Nasenspray", 3 * tag + 9 * stunde),
      ("Nasenspray", 3 * tag + 2 * stunde),
      ("Paracetamol 500 mg", 2 * tag + 1 * stunde),
      ("Vitamin D", 1 * tag + 6 * stunde),
      ("Ibuprofen 400 mg", 1 * tag + 1 * stunde),
      ("Nasenspray", 5 * stunde),
      ("Ibuprofen 400 mg", 40 * minute),
    ]
    return eintraege.map { ($0.0, basis.addingTimeInterval(-$0.1)) }
  }
}
#endif
