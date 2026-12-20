import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss

  @State private var mode = AppSettings.mode
  @State private var apiUrl = AppSettings.apiBaseUrl
  @State private var apiKeyUrl = AppSettings.apiKeyBaseUrl
  @State private var cloudflareUrl = AppSettings.cloudflareBaseUrl
  @State private var cfClientId = AppSettings.cfAccessClientId
  @State private var cfClientSecret = AppSettings.cfAccessClientSecret
  @State private var apiKey = AppSettings.apiKey
  @State private var certsOk = CertSource().sindVorhanden
  @State private var certOrt = CertSource().locationLabel
  @State private var eigenerCertOrdner = CertSource().eigenerOrdner
  @State private var zeigeOrdnerwahl = false
  @State private var meldung: String?
  @State private var infoTitel: String?
  @State private var infoText: String?
  @State private var restoreBestaetigen = false
  @State private var exportDokument: BackupDokument?
  @State private var zeigeImport = false
  private let certSource = CertSource()

  @FocusState private var urlFokus: Bool
  @FocusState private var keyFokus: Bool
  @FocusState private var cfIdFokus: Bool
  @FocusState private var cfSecretFokus: Bool

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        MhKopf("Einstellungen", hauptaktion: {
          Button("Fertig") { dismiss() }
            .buttonStyle(MhHauptButtonStil(klein: true))
        })
        datenquelle
        if mode == .apiKey { apiKeySektion }
        if mode == .api { mtlsSektion }
        if mode == .cloudflare { cloudflareSektion }
        if mode == .demo { backupSektion }
        erklaerung
      }
      .padding(.horizontal, Mh.rand)
      .padding(.top, Mh.abstand5)
      .padding(.bottom, Mh.abstand8)
    }
    .background(Mh.bg.ignoresSafeArea())
    .alert(
      "Hinweis", isPresented: .init(get: { meldung != nil }, set: { if !$0 { meldung = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(meldung ?? "")
    }
    .alert("Backup wiederherstellen?", isPresented: $restoreBestaetigen) {
      Button("Abbrechen", role: .cancel) {}
      Button("Backup auswählen") { zeigeImport = true }
    } message: {
      Text(
        "Alle aktuell lokal gespeicherten Einträge werden durch den Inhalt des "
          + "Backups ersetzt. Dieser Vorgang kann nicht rückgängig gemacht werden.")
    }
    .sheet(
      isPresented: .init(get: { infoText != nil }, set: { if !$0 { infoText = nil } })
    ) {
      InfoSheet(titel: infoTitel ?? "", text: infoText ?? "")
    }
    .fileExporter(
      isPresented: .init(get: { exportDokument != nil }, set: { if !$0 { exportDokument = nil } }),
      document: exportDokument,
      contentType: .json,
      defaultFilename: LocalBackupService.dateiname()
    ) { ergebnis in
      switch ergebnis {
      case .success: meldung = "Backup gespeichert."
      case .failure(let fehler): meldung = "Backup fehlgeschlagen: \(fehler.localizedDescription)"
      }
    }
    .fileImporter(isPresented: $zeigeImport, allowedContentTypes: [.json]) { ergebnis in
      wiederherstellen(ergebnis)
    }
  }

  // MARK: - Sektionen

  private var datenquelle: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel("Datenquelle")
      ModusZeile(
        gewaehlt: mode == .api, titel: "Server (mTLS-API)",
        untertitel: "Client-Zertifikat, API-Key optional"
      ) { setzeModus(.api) }
      MhTrennlinie()
      ModusZeile(
        gewaehlt: mode == .apiKey, titel: "Server (API-Key)",
        untertitel: "API-Key empfohlen (ohne Zertifikat)"
      ) { setzeModus(.apiKey) }
      MhTrennlinie()
      ModusZeile(
        gewaehlt: mode == .cloudflare, titel: "Server (Cloudflare Access)",
        untertitel: "Service Token, API-Key optional"
      ) { setzeModus(.cloudflare) }
      MhTrennlinie()
      ModusZeile(
        gewaehlt: mode == .demo, titel: "Lokal (SQLite)",
        untertitel: "Einträge bleiben nur auf diesem Gerät"
      ) { setzeModus(.demo) }
    }
  }

  private func setzeModus(_ neu: DataSourceMode) {
    mode = neu
    AppSettings.mode = neu
  }

  /// Der API-Key wird in allen Server-Modi mitgesendet, falls hinterlegt –
  /// manche Instanzen verlangen mTLS bzw. Cloudflare Access UND Key.
  private func apiKeyFeld(hilfe: String?) -> some View {
    MhFeld("API-Key", zusatz: "optional", hinweis: hilfe) {
      GeheimEingabe(wert: $apiKey, platzhalter: "API-Key", fokus: $keyFokus)
        .onChange(of: apiKey) { neu in AppSettings.apiKey = neu }
    }
  }

  private var apiKeySektion: some View {
    VStack(alignment: .leading, spacing: Mh.abstand4) {
      MhGruppenLabel("Server (API-Key)").padding(.bottom, -Mh.abstand4)
      UrlFeld(wert: $apiKeyUrl, fokus: $urlFokus) { AppSettings.apiKeyBaseUrl = $0 }
      apiKeyFeld(hilfe: "Empfohlen. Ohne API-Key nur für interne Testzwecke.")
    }
  }

  /// Cloudflare Access prüft das Service Token am Rand und reicht die
  /// Anfrage erst danach an den Server weiter. Der API-Key ist wie im
  /// mTLS-Modus optional – für Server, die dahinter weiter ihren eigenen
  /// Key verlangen.
  private var cloudflareSektion: some View {
    VStack(alignment: .leading, spacing: Mh.abstand4) {
      MhGruppenLabel("Server (Cloudflare Access)").padding(.bottom, -Mh.abstand4)
      UrlFeld(wert: $cloudflareUrl, fokus: $urlFokus) { AppSettings.cloudflareBaseUrl = $0 }
      GeheimFeld(
        wert: $cfClientId, fokus: $cfIdFokus, titel: "Client-ID",
        hinweis: "Client-ID des Service Tokens, endet üblicherweise auf „.access“."
      ) { AppSettings.cfAccessClientId = $0 }
      GeheimFeld(
        wert: $cfClientSecret, fokus: $cfSecretFokus, titel: "Client-Secret",
        hinweis: "Beide Teile nötig. Service Tokens laufen ab, standardmäßig "
          + "nach einem Jahr."
      ) { AppSettings.cfAccessClientSecret = $0 }
      apiKeyFeld(hilfe: nil)
    }
  }

  private var mtlsSektion: some View {
    VStack(alignment: .leading, spacing: Mh.abstand4) {
      MhGruppenLabel("Server (mTLS-API)").padding(.bottom, -Mh.abstand4)
      UrlFeld(wert: $apiUrl, fokus: $urlFokus) { AppSettings.apiBaseUrl = $0 }
      zertifikatsBlock
      apiKeyFeld(hilfe: nil)
    }
  }

  /// Status der Client-Zertifikate samt Ordnerwahl. Standard bleibt der
  /// App-Ordner in der Dateien-App; alternativ lässt sich ein beliebiger
  /// Ordner auswählen, auf den die App per security-scoped Bookmark
  /// zugreift – dieselbe Bedienung wie in „Hello Baby“.
  private var zertifikatsBlock: some View {
    VStack(alignment: .leading, spacing: Mh.abstand2) {
      MhHinweis(
        zertifikatsText,
        titel: certsOk ? "Zertifikate gefunden" : "Keine Zertifikate gefunden",
        art: certsOk ? .erfolg : .fehler)
      Button {
        zeigeOrdnerwahl = true
      } label: {
        MhButtonInhalt("Zertifikats-Ordner wählen", symbol: "MhFolder")
      }
      .buttonStyle(MhZweitButtonStil(breit: true))
      .padding(.top, Mh.abstand1)
      if eigenerCertOrdner {
        Button {
          certSource.nutzeStandardOrdner()
          pruefeZertifikate()
        } label: {
          MhButtonInhalt("Standard: App-Ordner (Dateien-App)", symbol: "MhFolder")
        }
        .buttonStyle(MhZweitButtonStil(breit: true))
      }
      Button {
        pruefeZertifikate()
        meldung = certsOk ? "Zertifikate gefunden." : "Keine Zertifikate gefunden."
      } label: {
        MhButtonInhalt("Erneut prüfen", symbol: "MhRefresh", symbolGroesse: Mh.symbolKlein)
      }
      .buttonStyle(.mhText)
    }
    // Bewusst hier und nicht am Wurzel-View: dort hängt bereits der Importer
    // für Backups, und zwei fileImporter am selben View vertragen sich nicht.
    .fileImporter(isPresented: $zeigeOrdnerwahl, allowedContentTypes: [.folder]) { ergebnis in
      if case .success(let url) = ergebnis {
        do {
          try certSource.uebernehmeOrdner(url: url)
        } catch {
          meldung = "Ordner konnte nicht übernommen werden: \(error.localizedDescription)"
        }
        pruefeZertifikate()
      }
    }
  }

  private var zertifikatsText: String {
    let ort = "\(CertSource.certFileName) & \(CertSource.keyFileName) – \(certOrt)"
    guard !eigenerCertOrdner else { return ort }
    return ort + "\nPer Dateien-App in den Ordner der App „Medikamenten-Tracker“ kopieren oder "
      + "unten einen eigenen Ordner wählen."
  }

  private func pruefeZertifikate() {
    // Nebenbei: legt die Hinweisdatei an, falls sie fehlt. Damit laesst sich
    // der App-Ordner in der Dateien-App auch ohne Neustart hervorholen.
    AppOrdner.sichtbarMachen()
    certsOk = certSource.sindVorhanden
    certOrt = certSource.locationLabel
    eigenerCertOrdner = certSource.eigenerOrdner
  }

  private var backupSektion: some View {
    VStack(alignment: .leading, spacing: Mh.abstand2) {
      MhGruppenLabel("Backup").padding(.bottom, -Mh.abstand2)
      Button {
        exportieren()
      } label: {
        MhButtonInhalt("In iCloud speichern", symbol: "MhSave")
      }
      .buttonStyle(MhZweitButtonStil(breit: true))
      Button {
        restoreBestaetigen = true
      } label: {
        MhButtonInhalt("Backup wiederherstellen", symbol: "MhUndo")
      }
      .buttonStyle(MhZweitButtonStil(breit: true))
      Text("Im Dateidialog iCloud Drive als Ziel wählen.")
        .mhText(.small)
        .foregroundStyle(Mh.textSecondary)
    }
  }

  private var erklaerung: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel("Erklärung")
      Button {
        infoTitel = "Aufbau API"
        infoText = SettingsView.apiInfoText
      } label: {
        MhListenZeile("Aufbau API", symbol: "MhCloud", pfeil: true)
      }
      .buttonStyle(.plain)
      MhTrennlinie()
      Button {
        infoTitel = "Aufbau Datenbank"
        infoText = SettingsView.dbInfoText
      } label: {
        MhListenZeile("Aufbau Datenbank", symbol: "MhFile", pfeil: true)
      }
      .buttonStyle(.plain)
    }
  }

  // MARK: - Backup-Logik

  private func exportieren() {
    Task {
      do {
        let rows = try await DemoService.shared.exportRows()
        exportDokument = BackupDokument(daten: try LocalBackupService.exportJson(rows))
      } catch {
        meldung = "Backup fehlgeschlagen: \(error.localizedDescription)"
      }
    }
  }

  private func wiederherstellen(_ ergebnis: Result<URL, Error>) {
    Task {
      do {
        let url = try ergebnis.get()
        guard url.startAccessingSecurityScopedResource() else {
          throw ServiceError(message: "Datei ließ sich nicht öffnen.")
        }
        defer { url.stopAccessingSecurityScopedResource() }
        let rows = try LocalBackupService.parseUndValidiere(
          try LocalBackupService.leseBegrenzt(url))
        try await DemoService.shared.replaceAll(rows)
        meldung = "Wiederherstellung erfolgreich: \(rows.count) Einträge."
      } catch {
        meldung = "Wiederherstellung fehlgeschlagen: \(error.localizedDescription)"
      }
    }
  }
}

// MARK: - Bausteine

/// Eine Datenquelle als Listenzeile; die gewählte trägt ein Häkchen.
private struct ModusZeile: View {
  let gewaehlt: Bool
  let titel: String
  let untertitel: String
  let onWahl: () -> Void

  var body: some View {
    Button(action: onWahl) {
      HStack(spacing: Mh.abstand3) {
        VStack(alignment: .leading, spacing: 2) {
          Text(titel)
            .font(.custom(MhSchrift.medium, size: 16, relativeTo: .body))
            .foregroundStyle(Mh.textStrong)
          Text(untertitel).mhText(.small).foregroundStyle(Mh.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        MhSymbol("MhCheck")
          .foregroundStyle(Mh.textGreen)
          .opacity(gewaehlt ? 1 : 0)
      }
      .padding(.vertical, Mh.abstand3)
      .frame(minHeight: 52)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(gewaehlt ? [.isSelected] : [])
  }
}

/// Verdecktes Feld mit Label und Hinweis – für die beiden Hälften des
/// Cloudflare Service Tokens.
private struct GeheimFeld: View {
  @Binding var wert: String
  var fokus: FocusState<Bool>.Binding
  let titel: String
  let hinweis: String
  let onAenderung: (String) -> Void

  var body: some View {
    MhFeld(titel, hinweis: hinweis) {
      GeheimEingabe(wert: $wert, platzhalter: titel, fokus: fokus)
        .onChange(of: wert) { neu in onAenderung(neu) }
    }
  }
}

private struct UrlFeld: View {
  @Binding var wert: String
  var fokus: FocusState<Bool>.Binding
  let onAenderung: (String) -> Void

  var body: some View {
    MhFeld("API-URL", hinweis: "Basis-URL der API inkl. abschließendem /") {
      TextField("https://…", text: $wert)
        .textFieldStyle(.mh)
        .keyboardType(.URL)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .focused(fokus)
        .onChange(of: wert) { neu in onAenderung(neu) }
        .mhFokus(fokus.wrappedValue)
    }
  }
}

private struct InfoSheet: View {
  let titel: String
  let text: String
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        MhKopf(titel, hauptaktion: {
          Button("Schließen") { dismiss() }
            .buttonStyle(MhHauptButtonStil(klein: true))
        })
        Text(text)
          .mhText(.body)
          .foregroundStyle(Mh.text)
          .textSelection(.enabled)
      }
      .padding(.horizontal, Mh.rand)
      .padding(.top, Mh.abstand5)
      .padding(.bottom, Mh.abstand8)
    }
    .background(Mh.bg.ignoresSafeArea())
  }
}

/// FileDocument-Hülle für den Export-Dialog.
struct BackupDokument: FileDocument {
  static let readableContentTypes: [UTType] = [.json]
  let daten: Data

  init(daten: Data) { self.daten = daten }

  init(configuration: ReadConfiguration) throws {
    daten = configuration.file.regularFileContents ?? Data()
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: daten)
  }
}

// MARK: - Info-Texte (wie in der Android-App; die Teile zur Ablage auf dem Gerät sind eigene)

extension SettingsView {
  static let apiInfoText = """
    Kurz gesagt

    Im Modus "Lokal (SQLite)" bleibt alles auf diesem Gerät. Dann ist diese Seite nicht nötig.

    In den Server-Modi speichert die App ihre Einträge auf einem eigenen Server, damit mehrere Geräte dieselben Daten sehen. Dafür braucht der Server eine kleine Schnittstelle (API), die die Aufrufe unten beantwortet. Diese Schnittstelle gehört nicht zur App, man richtet sie selbst ein.

    Eigenen Server einrichten

    1. Man braucht Webspace oder einen Server mit HTTPS, PHP und einer MariaDB- oder MySQL-Datenbank. Ein übliches Hosting-Paket genügt.
    2. In der Datenbank die Tabelle anlegen. Der Befehl dafür steht unter "Aufbau Datenbank".
    3. Einen Ordner anlegen, zum Beispiel https://example.org/medikamenten-tracker/, und dort eine Datei api.php ablegen, die die Aufrufe unten beantwortet. Diese Seite enthält alles, was ein Entwickler oder eine KI braucht, um die Datei zu schreiben.
    4. Einen langen, zufälligen API-Key festlegen. Der Server antwortet nur, wenn die Anfrage ihn im Header "X-API-Key" mitbringt, sonst mit dem Status 401.
    5. In der App die Datenquelle "Server (API-Key)" wählen, als Adresse den Ordner mit Schrägstrich am Ende eintragen (https://example.org/medikamenten-tracker/) und den Key hinterlegen. "api.php" hängt die App selbst an.

    Grundregeln

    • Alle Antworten sind JSON in UTF-8.
    • Fehler kommen als {"error": "Text"} mit passendem HTTP-Status: 400 bei falscher Eingabe, 401 bei fehlendem oder falschem Key, 404 bei unbekanntem Aufruf.
    • Zeitpunkte speichert der Server in UTC. In Antworten stehen sie als ISO 8601 mit Zeitzonen-Angabe, zum Beispiel 2026-06-21T14:30:00+02:00.
    • Ein Eintrag sieht immer so aus: {"id": 42, "medikament": "Ibuprofen 400mg", "time": "2026-06-21T14:30:00+02:00"}

    Diese Aufrufe braucht die App

    • GET <Basis-URL>api.php?action=stats
      Füllt die Startseite und die Statistik.
      Antwort: {"today": {...}, "week": {...}, "threeWeeks": {...}, "month": {...}, "last": {...}}
      Die vier Zeiträume sind heute, die letzten 7, 21 und 30 Tage. Jeder enthält "total" (Anzahl der Einträge) und "medikamente", eine Liste wie [{"medikament": "Ibuprofen 400mg", "anzahl": 3}], die häufigsten zuerst.
      "last" ist der letzte Eintrag. Gibt es noch keinen, steht dort null.

    • GET <Basis-URL>api.php?action=list
      Alle Einträge, neueste zuerst. Mit &limit=50 nur die neuesten 50 (erlaubt sind 1 bis 1000).
      Antwort: {"last": {...}, "entries": [...], "total": 123}. "total" zählt immer alle Einträge.

    • POST <Basis-URL>api.php?action=add
      Legt einen Eintrag an.
      Body: {"medikament": "Ibuprofen 400mg", "time": "2026-06-21T14:30:00+02:00"}
      "medikament" ist freier Text, nicht leer und höchstens 200 Zeichen lang. "time" darf fehlen, dann nimmt der Server die aktuelle Uhrzeit.
      Antwort: {"ok": true, "id": 42, "medikament": "Ibuprofen 400mg", "time": "2026-06-21T14:30:00+02:00"}

    • POST <Basis-URL>api.php?action=delete
      Löscht einen Eintrag nach ID. Body: {"id": 42}
      Antwort: {"ok": true, "removed": 42}. "ok" ist false, wenn es die ID nicht gab.

    • POST <Basis-URL>api.php?action=undo_last
      Löscht den letzten Eintrag ("Rückgängig").
      Antwort: {"ok": true, "removed": 42}. Gibt es keinen Eintrag, kommt 404.

    • GET <Basis-URL>api.php?action=verlauf&zeitraum=7t
      Liefert die fertig gerechneten Diagramme für die Ansicht "Verlauf". Zeiträume: 7t, 30t, 6m, 1j. Bei einem anderen Wert kommt 400.
      Der Aufbau der Antwort steht weiter unten. Fehlt dieser Aufruf auf dem Server, zeigt nur die Ansicht "Verlauf" eine Fehlermeldung, alles andere funktioniert.

    Weitere Aufrufe des Servers

    Die App nutzt ihn nicht. Er ist praktisch für andere Programme, etwa eine Haussteuerung.

    • GET <Basis-URL>api.php?action=last
      Letzter Eintrag, oder null, wenn es keinen gibt.

    Antwort von action=verlauf

    Der Server rechnet alles aus, die App zeichnet nur. Beispiel, gekürzt:

    {"version": 1, "app": "medikamente", "zeitraum": "7t", "zeitzone": "Europe/Berlin",
     "von": "2026-06-04", "bis": "2026-06-10", "buendel": "tag",
     "achse": [{"von": "2026-06-04", "bis": "2026-06-04", "label": "Do", "lang": "Donnerstag, 04.06.2026", "teilweise": false}],
     "zusammenfassung": [{"name": "Gaben", "wert": 12, "einheit": ""}],
     "diagramme": [{"id": "gaben", "art": "balken", "titel": "Gaben pro Tag", "einheit": "", "gestapelt": true,
       "reihen": [{"id": "m0", "name": "Ibuprofen 400mg", "farbe": "data-1", "werte": [1, 2, null]}]}]}

    • "achse" hat einen Eintrag je Balken, von alt nach neu. Bei 7t und 30t ist das ein Tag, bei 6m eine Kalenderwoche (26 Wochen), bei 1j ein Monat (12 Monate). "label" ist die kurze Beschriftung, "lang" die ausgeschriebene. "teilweise" ist wahr beim Abschnitt, der noch läuft: heute, die laufende Woche oder der laufende Monat.
    • Bei Woche und Monat stehen die Werte als Durchschnitt pro Tag.
    • "zusammenfassung" sind die Kennzahlen über den Diagrammen.
    • Jedes Diagramm hat "id", "art", "titel" und "einheit".
      art "balken": "gestapelt" (wahr oder falsch) und "reihen". Jede Reihe hat "id", "name", "farbe" und "werte" mit genau so vielen Zahlen wie "achse". null bedeutet Lücke, 0 bedeutet nichts an diesem Tag.
      art "kurve": wie Balken, als Linie gezeichnet.
      art "kreis": "segmente" mit "id", "name", "farbe" und "wert".
    • "farbe" ist ein Name von "data-1" bis "data-6", kein Farbwert.

    Der Server der Entwickler liefert für den Medikamenten-Tracker: Balken "Gaben pro Tag", gestapelt je Medikament (die fünf häufigsten, der Rest als "Weitere"), und Kreis "Anteile je Medikament". Die App zeichnet jedes Diagramm, das der Server schickt.

    Anmeldung

    • Die App sendet den Header "X-API-Key: <Key>" in allen Server-Modi mit, sobald ein Key eingetragen ist.
    • "Server (API-Key)": Der Key ist der einzige Schutz. Unbedingt HTTPS verwenden.
    • "Server (mTLS-API)": zusätzlich ein Client-Zertifikat (client.crt und client.key). Das Zertifikat prüft der Webserver, nicht die api.php. Der Server der Entwickler verlangt bei gültigem Zertifikat keinen Key mehr.
    • "Server (Cloudflare Access)": zusätzlich die Header "CF-Access-Client-Id: <ID>" und "CF-Access-Client-Secret: <Secret>". Cloudflare prüft sie, bevor die Anfrage den Server erreicht. Der Key bleibt nötig.
    """

  static let dbInfoText = """
    Es gibt zwei Datenbanken, je nach Datenquelle: eine auf diesem Gerät und eine auf dem eigenen Server.

    Auf diesem Gerät (Modus "Lokal (SQLite)")

    Die App speichert alle Einträge in der Datei medikamenten_demo.db im Ordner der App. Dieser Ordner ist auch in der Dateien-App zu sehen. Wer die Datei dort löscht, löscht alle Einträge. Es findet keine Synchronisation statt. Die App legt die Tabelle selbst an, man muss nichts einrichten.

    Tabelle "entries":

    • id
      INTEGER, Primärschlüssel (Auto-Increment)

    • medikament
      TEXT, Name des Medikaments (Freitext)

    • time
      TEXT, Zeitpunkt als ISO 8601 in UTC gespeichert (dadurch chronologisch sortierbar), Anzeige in lokaler Zeit

    Die Statistik (heute / 7 Tage / 3 Wochen / 30 Tage) wird lokal aus diesen Einträgen berechnet – mit Aufschlüsselung je Medikament wie die Server-API. Die Ansicht "Verlauf" zeigt in diesem Modus nur Beispieldaten, echte Diagramme rechnet ein Server.

    Auf dem eigenen Server (Server-Modi)

    Der Server braucht eine Tabelle mit denselben Feldern. Für MariaDB oder MySQL legt dieser Befehl sie an:

    CREATE TABLE entries (
      id INT AUTO_INCREMENT PRIMARY KEY,
      medikament VARCHAR(200) NOT NULL,
      time DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
    ) CHARACTER SET utf8mb4;

    • medikament: freier Text, höchstens 200 Zeichen
    • time: Zeitpunkt in UTC

    Welche Aufrufe der Server beantworten muss, steht unter "Aufbau API".

    Sicherung & Gerätewechsel

    Die Einträge liegen in der SQLite-Datei im Ordner der App und werden \
    vom iCloud-Backup mitgesichert – nach einer Wiederherstellung sind sie also wieder da.

    Der API-Key liegt dagegen nicht in den Einstellungen, sondern in der Keychain. \
    Er wandert beim Direkttransfer auf ein neues Gerät (Schnellstart) und im \
    verschlüsselten Backup über den Computer mit, lässt sich aus einem \
    iCloud-Backup aber nicht wiederherstellen. Das ist Absicht: der Schlüssel \
    soll nicht auf fremden Servern liegen. Nach einer Wiederherstellung aus \
    iCloud muss er einmal neu eingetragen werden.

    Client-Zertifikate (client.crt / client.key) liegen im App-Ordner der \
    Dateien-App und sind nach einem Gerätewechsel gegebenenfalls neu abzulegen. \
    Alternativ lässt sich oben ein beliebiger anderer Ordner auswählen; der \
    Zugriff darauf wird als Lesezeichen gespeichert. Nach einer \
    Wiederherstellung auf einem neuen Gerät zeigt das Lesezeichen ins Leere – \
    die App meldet das und bittet darum, den Ordner erneut auszuwählen.

    Unabhängig davon lässt sich hier jederzeit ein eigenes Backup als \
    JSON-Datei sichern und wieder einspielen.
    """
}
