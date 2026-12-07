import Foundation
import XCTest

@testable import medikamente

/// App-eigene Tests der Ansicht „Verlauf“: die Beispielantworten des lokalen
/// Modus, die Ablage im Zwischenspeicher je Zugang und Zeitraum und die
/// Unterscheidung zwischen fehlender Verbindung und Absage des Servers.
///
/// Alle Antworten und Adressen sind erfunden; es geht nichts an einen Server.
final class MedikamenteVerlaufTests: XCTestCase {

  private func neuerSpeicher() -> VerlaufSpeicher {
    VerlaufSpeicher(
      ordner: FileManager.default.temporaryDirectory
        .appendingPathComponent("verlauf-test-\(UUID().uuidString)", isDirectory: true))
  }

  /// Erfundene Antwort aus dem Test-Bundle (Ordner `Beispiele`).
  private func daten(_ name: String) throws -> Data {
    let url = try XCTUnwrap(
      Bundle(for: MedikamenteVerlaufTests.self).url(forResource: name, withExtension: "json"),
      "Beispiel \(name).json fehlt im Test-Bundle")
    return try Data(contentsOf: url)
  }

  // MARK: - Beispielantworten (lokaler Modus)

  /// Die Beispielantworten liegen im App-Bundle und lassen sich für alle vier
  /// Zeiträume zeichnen.
  func testBeispielantwortenLiegenImAppBundle() throws {
    XCTAssertEqual(VerlaufModell.zeitraeume, ["7t", "30t", "6m", "1j"])
    for zeitraum in VerlaufModell.zeitraeume {
      guard case .daten(let antwort, let stand, let beispiel) = VerlaufModell.beispiel(zeitraum: zeitraum)
      else {
        XCTFail("Beispiel für \(zeitraum) fehlt oder ist unlesbar")
        continue
      }
      XCTAssertTrue(beispiel, "als Beispiel gekennzeichnet")
      XCTAssertNil(stand)
      XCTAssertTrue(antwort.unterstuetzt)
      XCTAssertEqual(antwort.app, "medikamente")
      XCTAssertEqual(antwort.zeitraum, zeitraum)
      XCTAssertEqual(antwort.zusammenfassung.map(\.name), ["Gaben", "Medikamente"])
      XCTAssertEqual(antwort.sichtbareDiagramme.map(\.art), ["balken", "kreis"])
      XCTAssertEqual(antwort.sichtbareDiagramme.map(\.id), ["gaben", "anteile"])
      XCTAssertFalse(antwort.sichtbareDiagramme.contains { VerlaufMass.istLeer($0) })
      let balken = antwort.sichtbareDiagramme[0]
      XCTAssertTrue(balken.gestapelt, "Gaben stehen je Medikament übereinander")
      XCTAssertLessThanOrEqual(balken.reihen.count, 6, "5 häufigste + „Weitere“")
      XCTAssertTrue(balken.reihen.allSatisfy { $0.werte.count == antwort.achse.count })
      XCTAssertLessThanOrEqual(antwort.sichtbareDiagramme[1].segmente.count, 6)
    }
  }

  /// Das Beispiel für 30 Tage enthält einen langen Namen und „Weitere“ –
  /// daran zeigen die Bildschirmfotos, dass Legende und Tabelle umbrechen.
  func testBeispielMitLangemNamenUndWeitere() throws {
    guard case .daten(let antwort, _, _) = VerlaufModell.beispiel(zeitraum: "30t") else {
      return XCTFail("Beispiel für 30t fehlt")
    }
    let namen = antwort.sichtbareDiagramme[0].reihen.map(\.name)
    XCTAssertEqual(namen.last, "Weitere")
    XCTAssertTrue(namen.contains { $0.count > 20 }, "ein langer Medikamentenname")
    XCTAssertEqual(antwort.sichtbareDiagramme[1].segmente.map(\.name), namen)
  }

  func testUnbekannterZeitraumOhneBeispiel() {
    guard case .fehler = VerlaufModell.beispiel(zeitraum: "alles") else {
      return XCTFail("für einen Zeitraum ohne Beispiel steht ein Satz, kein Diagramm")
    }
  }

  /// Noch kein Medikament eingetragen: keine Reihen, keine Segmente. Beide
  /// Diagramme zeigen den Leerzustand statt einer leeren Zeichnung.
  func testAntwortOhneMedikamenteIstLeer() throws {
    let antwort = try VerlaufLeser.lesen(try daten("medikamente-leer"))
    XCTAssertTrue(antwort.unterstuetzt)
    XCTAssertEqual(antwort.sichtbareDiagramme.map(\.id), ["gaben", "anteile"])
    XCTAssertTrue(antwort.sichtbareDiagramme.allSatisfy { VerlaufMass.istLeer($0) })
  }

  // MARK: - Zwischenspeicher je Zugang und Zeitraum

  func testSchluesselTrenntZugangUndZeitraum() {
    let a = "apiKey|https://a.example/medikamenten-tracker/"
    let b = "apiKey|https://b.example/medikamenten-tracker/"
    let mTLS = "api|https://a.example/medikamenten-tracker/"
    let schluessel = [
      VerlaufModell.schluessel(zugang: a, zeitraum: "30t"),
      VerlaufModell.schluessel(zugang: a, zeitraum: "7t"),
      VerlaufModell.schluessel(zugang: b, zeitraum: "30t"),
      VerlaufModell.schluessel(zugang: mTLS, zeitraum: "30t"),
    ]
    XCTAssertEqual(Set(schluessel).count, 4)
    XCTAssertEqual(Set(schluessel.map(VerlaufSpeicher.dateiname)).count, 4, "je Schlüssel eine Datei")
    XCTAssertEqual(
      VerlaufModell.schluessel(zugang: a, zeitraum: "30t"),
      VerlaufModell.schluessel(zugang: a, zeitraum: "30t"))
    XCTAssertTrue(schluessel.allSatisfy { $0.hasPrefix("medikamente/") })
  }

  /// Ohne Verbindung erscheint nur der Stand desselben Zugangs und Zeitraums,
  /// nie der eines anderen Servers oder Zeitraums.
  func testOhneVerbindungNurDerEigeneStand() async throws {
    let speicher = neuerSpeicher()
    defer { speicher.leeren() }
    let a = "apiKey|https://a.example/medikamenten-tracker/"
    let b = "apiKey|https://b.example/medikamenten-tracker/"
    let roh = try daten("medikamente-30t")
    let offline = ServiceError(message: "Keine Verbindung", netzfehler: .nieGesendet)

    let frisch = await VerlaufLader.lade(
      schluessel: VerlaufModell.schluessel(zugang: a, zeitraum: "30t"), speicher: speicher,
      istNetzfehler: VerlaufModell.istNetzfehler, abruf: { roh })
    guard case .daten(let antwort, let stand, let beispiel) = frisch else {
      return XCTFail("frische Antwort erwartet")
    }
    XCTAssertNil(stand)
    XCTAssertFalse(beispiel)

    let gleicher = await VerlaufLader.lade(
      schluessel: VerlaufModell.schluessel(zugang: a, zeitraum: "30t"), speicher: speicher,
      istNetzfehler: VerlaufModell.istNetzfehler, abruf: { throw offline })
    guard case .daten(let alt, let altStand, _) = gleicher else {
      return XCTFail("gespeicherter Stand erwartet")
    }
    XCTAssertEqual(alt, antwort)
    XCTAssertNotNil(altStand, "mit „Stand: …“ gekennzeichnet")

    let andererZeitraum = await VerlaufLader.lade(
      schluessel: VerlaufModell.schluessel(zugang: a, zeitraum: "7t"), speicher: speicher,
      istNetzfehler: VerlaufModell.istNetzfehler, abruf: { throw offline })
    XCTAssertEqual(andererZeitraum, .fehler(VerlaufLader.ohneVerbindung))

    let andererServer = await VerlaufLader.lade(
      schluessel: VerlaufModell.schluessel(zugang: b, zeitraum: "30t"), speicher: speicher,
      istNetzfehler: VerlaufModell.istNetzfehler, abruf: { throw offline })
    XCTAssertEqual(andererServer, .fehler(VerlaufLader.ohneVerbindung))
  }

  // MARK: - Verbindung fehlt oder Server lehnt ab

  func testNurVerbindungsproblemeGeltenAlsNetzfehler() {
    XCTAssertTrue(VerlaufModell.istNetzfehler(ServiceError(message: "x", netzfehler: .nieGesendet)))
    XCTAssertTrue(VerlaufModell.istNetzfehler(ServiceError(message: "x", netzfehler: .mehrdeutig)))
    XCTAssertFalse(VerlaufModell.istNetzfehler(ServiceError(message: "Fehler 401", statusCode: 401)))
    XCTAssertFalse(VerlaufModell.istNetzfehler(ServiceError(message: "Unerwartete Antwort")))
    XCTAssertFalse(VerlaufModell.istNetzfehler(CancellationError()))
  }

  /// Eine Absage des Servers wird gemeldet, auch wenn ein alter Stand
  /// gespeichert ist.
  func testServerfehlerWirdNichtUeberdeckt() async throws {
    let speicher = neuerSpeicher()
    defer { speicher.leeren() }
    let schluessel = VerlaufModell.schluessel(
      zugang: "apiKey|https://a.example/medikamenten-tracker/", zeitraum: "30t")
    speicher.speichern(schluessel: schluessel, daten: try daten("medikamente-30t"))

    for status in [400, 401, 404] {
      let absage = ServiceError(message: "Fehler \(status): abgelehnt", statusCode: status)
      let zustand = await VerlaufLader.lade(
        schluessel: schluessel, speicher: speicher,
        istNetzfehler: VerlaufModell.istNetzfehler, abruf: { throw absage })
      XCTAssertEqual(zustand, .fehler("Fehler \(status): abgelehnt"))
    }
  }
}
