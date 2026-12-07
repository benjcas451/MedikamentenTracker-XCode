import XCTest

/// Bildschirmfotos für Pull Requests (Minze & Honig 2.0).
///
/// Läuft im Workflow „Bildschirmfotos“; hell/dunkel und Schriftgröße stellt
/// der Workflow am Simulator ein und reicht den Namen der Variante als
/// MH_VARIANTE durch (TEST_RUNNER_MH_VARIANTE). Die App startet im lokalen
/// Modus mit einer eigenen Datenbank voller erfundener Einträge
/// (`-MhBildschirmfotos 1`, nur in Debug-Builds), echte Daten bleiben
/// unberührt. Die Ansicht „Verlauf“ zeigt dabei die mitgelieferten, erfundenen
/// Beispielantworten; weitere Zustände reicht der Test über die Umgebung
/// herein (siehe medikamente/Bildschirmfotos.swift).
final class ScreenshotTests: XCTestCase {

  override func setUp() {
    continueAfterFailure = true
  }

  @MainActor
  func testAnsichten() throws {
    let app = starte()

    // Warten, bis die Testdaten geladen sind.
    _ = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Ibuprofen"))
      .firstMatch.waitForExistence(timeout: 15)
    foto(app, "01-start")

    // Ein Wischer geht direkt nach dem Start gelegentlich verloren; so lange
    // wischen (höchstens dreimal), bis der Titel aus dem Bild ist.
    let titel = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Medikamente"))
      .firstMatch
    for _ in 0..<3 {
      app.swipeUp()
      sleep(1)
      if !(titel.exists && titel.isHittable) { break }
    }
    foto(app, "02-liste")
    app.swipeDown()
    app.swipeDown()

    if tippe(knopf(app, "Andere Zeit")) {
      foto(app, "03-zeitwahl")
      tippe(knopf(app, "Abbrechen"))
    }

    if einstellungenOeffnen(app) {
      foto(app, "04-einstellungen")
      // Zeigt nur die Felder des Server-Modus; dank `-data_source_mode demo`
      // bleibt die Datenquelle des Laufs trotzdem lokal.
      if tippe(knopf(app, "Server (mTLS-API)")) {
        foto(app, "05-einstellungen-server")
      }
      tippe(knopf(app, "Fertig"))
    }
  }

  /// Ansicht „Verlauf“: alle vier Zeiträume mit den mitgelieferten
  /// Beispieldaten (darin ein langer Medikamentenname und „Weitere“), dazu
  /// Hinweis beim Antippen, Tabellen und die Zustände leer, anderes Format,
  /// ohne Verbindung und Fehler.
  @MainActor
  func testVerlauf() throws {
    let grosseSchrift =
      (ProcessInfo.processInfo.environment["MH_VARIANTE"] ?? "").contains("accessibility")

    for (taste, name) in [("30 Tage", "30t"), ("7 Tage", "7t"), ("6 Monate", "6m"), ("1 Jahr", "1j")] {
      let app = starte()
      guard oeffneVerlauf(app) else { continue }
      if name != "30t" { app.buttons[taste].tap() }
      foto(app, "10-verlauf-\(name)-1")
      // Große Schrift macht die Seite länger: beim Standard-Zeitraum ganz durchblättern.
      let seiten = grosseSchrift && name == "30t" ? 6 : (grosseSchrift ? 3 : 2)
      for seite in 2...(seiten + 1) {
        app.swipeUp()
        foto(app, "10-verlauf-\(name)-\(seite)", warte: 1)
      }
      app.terminate()
    }

    // Antippen zeigt den Hinweis neben der Stelle: links getippt steht er
    // rechts davon, rechts getippt links davon. Er nennt jedes Medikament
    // des Tages, auch das mit dem langen Namen.
    let app = starte()
    if oeffneVerlauf(app) {
      let balken = app.descendants(matching: .any)["diagramm-gaben"]
      if balken.waitForExistence(timeout: 5) {
        holeInsBild(balken, in: app)
        balken.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).tap()
        foto(app, "20-verlauf-hinweis-links", warte: 1)
        balken.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.6)).tap()
        foto(app, "21-verlauf-hinweis-rechts", warte: 1)
      }
      let tabelle = app.buttons["tabelle-anteile"]
      if tabelle.waitForExistence(timeout: 5) {
        holeInsBild(tabelle, in: app)
        tabelle.tap()
        app.swipeUp()
        foto(app, "23-verlauf-tabelle-ring", warte: 1)
      }
    }
    app.terminate()

    // Tabelle zu den gestapelten Balken: eine Spalte je Medikament.
    let tabellenApp = starte()
    if oeffneVerlauf(tabellenApp) {
      let tabelle = tabellenApp.buttons["tabelle-gaben"]
      if tabelle.waitForExistence(timeout: 5) {
        holeInsBild(tabelle, in: tabellenApp)
        tabelle.tap()
        foto(tabellenApp, "24-verlauf-tabelle-balken", warte: 1)
        tabellenApp.swipeUp()
        foto(tabellenApp, "24-verlauf-tabelle-balken-2", warte: 1)
      }
    }
    tabellenApp.terminate()

    // Zustände, die es im lokalen Modus sonst nicht gibt (nur Debug-Build,
    // siehe medikamente/Bildschirmfotos.swift). Die Antworten sind erfunden.
    let leer = try beispiel("medikamente-leer")
    let version2 = try beispiel("test-version-2")
    let zustaende: [(String, [String: String])] = [
      ("30-verlauf-leer", ["MH_VERLAUF_ANTWORT": leer]),
      ("31-verlauf-anderes-format", ["MH_VERLAUF_ANTWORT": version2]),
      ("32-verlauf-ohne-verbindung", ["MH_VERLAUF_OHNE_VERBINDUNG": "1"]),
      ("33-verlauf-fehler", ["MH_VERLAUF_FEHLER": "1"]),
    ]
    for (name, umgebung) in zustaende {
      let zustandsApp = starte(umgebung: umgebung)
      if oeffneVerlauf(zustandsApp) {
        foto(zustandsApp, name)
      }
      zustandsApp.terminate()
    }
  }

  // MARK: - Helfer

  /// Startet die App im lokalen Modus mit erfundenen Einträgen.
  @MainActor
  private func starte(umgebung: [String: String] = [:]) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += [
      "-MhBildschirmfotos", "1",
      "-data_source_mode", "demo",
      "-AppleLanguages", "(de)",
      "-AppleLocale", "de_DE",
    ]
    for (name, wert) in umgebung { app.launchEnvironment[name] = wert }
    app.launch()
    return app
  }

  /// Wechselt über den Schalter unter dem Titel in die Ansicht „Verlauf“.
  @MainActor
  private func oeffneVerlauf(_ app: XCUIApplication) -> Bool {
    let schalter = app.buttons["Verlauf"]
    guard schalter.waitForExistence(timeout: 15) else {
      XCTFail("Schalter „Verlauf“ nicht gefunden")
      return false
    }
    schalter.tap()
    XCTAssertTrue(app.buttons["30 Tage"].waitForExistence(timeout: 5), "Zeitraum-Schalter fehlt")
    return true
  }

  /// Schiebt die Seite in kleinen Zügen (ohne Schwung), bis das Element ganz
  /// zu sehen ist.
  @MainActor
  private func holeInsBild(_ element: XCUIElement, in app: XCUIApplication) {
    let fenster = app.windows.firstMatch.frame
    for _ in 0..<10 {
      let rahmen = element.frame
      let zuTief = rahmen.maxY > fenster.maxY - 60
      let zuHoch = rahmen.minY < fenster.minY + 110
      if !zuTief && !zuHoch { return }
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
      let ziel = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: zuTief ? 0.4 : 0.8))
      start.press(forDuration: 0.05, thenDragTo: ziel)
    }
  }

  /// Erfundene Antwort aus dem Test-Bundle (Ordner `Beispiele`).
  private func beispiel(_ name: String) throws -> String {
    let url = try XCTUnwrap(
      Bundle(for: ScreenshotTests.self).url(forResource: name, withExtension: "json"),
      "Beispiel \(name).json fehlt im Test-Bundle")
    return try String(contentsOf: url, encoding: .utf8)
  }

  /// Knopf, dessen Beschriftung den Text enthält (Symbole davor oder
  /// Untertitel dahinter stören so nicht).
  private func knopf(_ app: XCUIApplication, _ text: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
  }

  @discardableResult
  private func tippe(_ element: XCUIElement) -> Bool {
    guard element.waitForExistence(timeout: 5) else { return false }
    element.tap()
    return true
  }

  /// Der Einstellungs-Knopf heißt „Einstellungen“; ältere Fassungen hatten
  /// nur ein Zahnrad-Symbol ganz rechts in der Navigationsleiste.
  private func einstellungenOeffnen(_ app: XCUIApplication) -> Bool {
    if tippe(knopf(app, "Einstellungen")) { return true }
    if tippe(app.buttons["gearshape"]) { return true }
    let leiste = app.navigationBars.buttons
    guard leiste.count > 0 else { return false }
    leiste.element(boundBy: leiste.count - 1).tap()
    return true
  }

  private func foto(_ app: XCUIApplication, _ name: String, warte: UInt32 = 2) {
    sleep(warte)
    let variante = ProcessInfo.processInfo.environment["MH_VARIANTE"] ?? "standard"
    let anhang = XCTAttachment(screenshot: app.screenshot())
    anhang.name = "\(variante)-\(name)"
    anhang.lifetime = .keepAlways
    add(anhang)
  }
}
