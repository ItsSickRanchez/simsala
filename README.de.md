<div align="center">

<img src="assets/icon.png" width="128" height="128" alt="Simsala-Icon">

# Simsala

**Zeig drauf. Claude macht den Rest.**

Eine kleine Mac-App für die Menüleiste, die Claude an jede Stelle deines Bildschirms bringt.<br>
Shortcut drücken, auf eine Nachricht, ein Foto, ein Rezept oder eine Adresse zeigen, klicken – und den nächsten Schritt bekommen.

[![Neueste Version](https://img.shields.io/github/v/release/ItsSickRanchez/simsala?label=version&color=d97757)](https://github.com/ItsSickRanchez/simsala/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/ItsSickRanchez/simsala/total?color=3e6fe0)](https://github.com/ItsSickRanchez/simsala/releases)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111113?logo=apple)](#voraussetzungen)
[![Lizenz: MIT](https://img.shields.io/github/license/ItsSickRanchez/simsala?label=lizenz&color=2ea44f)](LICENSE)

[**Für Mac laden**](https://github.com/ItsSickRanchez/simsala/releases/latest/download/Simsala.zip) · [English](README.md) · [Changelog](CHANGELOG.md)

<br>

<img src="assets/demo-summary.png" width="820" alt="Simsala fasst einen Chat-Thread zusammen und entwirft eine Antwort">

</div>

> [!NOTE]
> **Inoffiziell.** Simsala ist ein unabhängiges Hobbyprojekt und steht in keiner Verbindung zu Anthropic. Es wird von Anthropic weder unterstützt noch gesponsert oder geprüft.

## Warum Simsala?

Text in ein Chatfenster kopieren nervt. Simsala spart sich das: Es erkennt, *worauf* du zeigst – einen Chat-Thread, ein Urlaubsfoto, einen QR-Code, eine IBAN – und schlägt vor, was ein Mensch als Nächstes tun würde.

| Du zeigst auf … | Simsala schlägt vor |
|---|---|
| einen langen Chat-Thread | Thread zusammenfassen · To-dos rausziehen · Antwort entwerfen |
| eine Bitte mit Deadline | Termin eintragen · Antwort entwerfen · Als Aufgabe |
| ein Rezept | ⚡ Einkaufsliste · ⚡ Rezept speichern · Ähnliche Rezepte |
| ein Urlaubsfoto | Wo ist das? · Flüge suchen · ⚡ Reiseidee merken |
| eine Adresse | ⚡ In Maps öffnen · ⚡ Route planen · ⚡ Kopieren |
| eine Fehlermeldung | Fehler lösen · Erklär mir das · Befehl vorschlagen |
| einen QR-Code | ⚡ Inhalt zeigen · Link prüfen · ⚡ Kopieren |

⚡ = passiert direkt auf dem Mac, ohne KI (z. B. landen Zutaten direkt in Apple Erinnerungen).

<div align="center">
<img src="assets/demo-calendar.png" width="820" alt="Simsala macht aus einer Chat-Nachricht einen Kalendereintrag">
</div>

## Funktionen

- **Zeigen & klicken** – jedes Element in jeder App: Nachrichten, Bilder, Tabellen, Links, ganze Fenster.
- **Passende Vorschläge** – drei nächste Schritte, die zur Auswahl passen, statt immer nur „Zusammenfassen“.
- **Ein-Klick-Aktionen** – Termine, Erinnerungen, Einkaufslisten, in Obsidian merken – ohne die App zu wechseln.
- **Chat direkt daneben** – Rückfragen tippen oder sprechen.
- **Zurück einfügen** – Antworten landen direkt im Textfeld, aus dem du kommst.
- **Eigene Schnellaktionen** – eigene Prompts in den Einstellungen anlegen.
- **Lokal zuerst** – Bilder werden auf dem Mac mit Apple Vision erkannt, sensible Daten wie IBANs lokal geprüft.

## Installation

1. [`Simsala.zip` laden](https://github.com/ItsSickRanchez/simsala/releases/latest/download/Simsala.zip), entpacken und **Simsala.app** in **Programme** ziehen.
2. Öffnen. macOS warnt, weil die App nicht notarisiert ist: **Systemeinstellungen → Datenschutz & Sicherheit → „Dennoch öffnen“** (nur einmal).
3. Der Einrichtungs-Assistent führt durch den Rest: Claude-Verbindung, Bedienungshilfen, Bildschirmaufnahme, Autostart.

<details>
<summary>„Dennoch öffnen“ fehlt?</summary>

```bash
xattr -dr com.apple.quarantine /Applications/Simsala.app
```
</details>

### Voraussetzungen

- macOS 14 Sonoma oder neuer (Apple Silicon und Intel)
- Eine Verbindung zu Claude, entweder
  - **empfohlen: eigener API-Key** aus der [Claude Console](https://platform.claude.com/) – laut Anthropic der vorgesehene Weg für Tools von Drittanbietern, oder
  - **[Claude Code](https://claude.com/claude-code)**, installiert und mit deinem Claude-Konto eingeloggt. Simsala startet dann das offizielle `claude`-Programm und sieht oder speichert deine Anmeldung nicht. Anthropic kann die Abo-Nutzung über Drittanbieter-Tools einschränken oder über Nutzungsguthaben abrechnen – siehe Anthropics [Hilfe zum Login](https://support.claude.com/en/articles/13189465-log-in-to-your-claude-account).

## Bedienung

| Taste | Aktion |
|---|---|
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Leertaste</kbd> | Simsala starten (änderbar) |
| Klicken | Element auswählen, Chat öffnet sich daneben |
| Shortcut 2× | ganze Seite / ganzes Fenster |
| Ziehen | Bereich auswählen |
| <kbd>↑</kbd> <kbd>↓</kbd> / Scrollen | Auswahl größer / kleiner |
| <kbd>Leertaste</kbd> halten | mehrere Elemente auswählen |
| <kbd>esc</kbd> | Abbrechen / schließen |

## Datenschutz

Simsala hat keinen eigenen Server, kein Konto, keine Analytics und kein Tracking. Der Entwickler bekommt keine Daten.

- **Update-Prüfung:** Einmal am Tag fragt Simsala bei der öffentlichen GitHub-API nach, ob es eine neue Version gibt (eine normale Anfrage ohne Daten über dich). Abschaltbar unter Einstellungen → Updates.
- **An Claude** geht nur, was du auswählst oder fragst (Text, Bildausschnitt) – über das offizielle `claude`-Programm oder deinen eigenen API-Key an `api.anthropic.com`. Es gelten die Bedingungen deines Claude-Kontos.
- **Lokal auf dem Mac:** Bilderkennung (Apple Vision), Spracherkennung, Prüfung sensibler Daten wie IBANs, und was Simsala über deine Gewohnheiten lernt (Einstellungen → Simsala-Brain → Alles vergessen).
- **Der API-Key** liegt im macOS-Schlüsselbund.
- **Andere Seiten** (Google Maps, Lens, Flights) öffnen sich nur in deinem Browser, wenn du auf eine solche Aktion klickst.

**Berechtigungen:** Bedienungshilfen (um zu sehen, worauf du zeigst), Bildschirmaufnahme (Ausschnitt der Auswahl), optional Mikrofon/Spracherkennung, Kalender und Erinnerungen – jeweils nur für die Funktion, die du nutzt.

## FAQ

<details>
<summary>Kostet Simsala etwas?</summary>

Nein. Simsala ist kostenlos und Open Source. Claude bezahlst du wie gewohnt – über deinen API-Key oder dein Claude-Abo.
</details>

<details>
<summary>Schickt oder postet Simsala etwas ohne zu fragen?</summary>

Nein. Termine, Erinnerungen u. Ä. legt Simsala nur an, wenn du es auslöst, und Nachrichten verschickt es nie selbst – es fügt Entwürfe ins Textfeld ein, senden tust du.
</details>

<details>
<summary>Warum ist die App nicht notarisiert?</summary>

Dafür braucht man einen kostenpflichtigen Apple-Entwickler-Account. Simsala ist ein kostenloses Hobbyprojekt und deshalb ad hoc signiert. Jede Zeile Code liegt hier offen, du kannst die App auch [selbst bauen](#selbst-bauen).
</details>

## Selbst bauen

```bash
git clone https://github.com/ItsSickRanchez/simsala.git
cd simsala
./build.sh               # bauen und nach /Applications installieren
./build.sh --no-install  # nur bauen
```

Braucht die Xcode Command Line Tools (`xcode-select --install`). macOS hängt Bedienungshilfen und Bildschirmaufnahme an die Signatur der App, darum signiert `build.sh` immer mit einem festen Zertifikat: `SIGN_ID` (von außen oder aus der `build.env` der Ausgabe), sonst mit dem ersten Signatur-Zertifikat auf diesem Mac. Nur wenn es keins gibt, wird ad hoc signiert – dann fragt macOS nach jedem Build neu. Zertifikat anlegen: Schlüsselbundverwaltung → Zertifikatsassistent → Zertifikat erstellen …, Typ „Codesignierung“. Ein bestimmtes nutzen: `SIGN_ID="Name des Zertifikats" ./build.sh`.

**Schalter ist an, aber der Haken wird nie grün?** Dann hängt ein alter Eintrag eines Builds mit anderer Signatur. Simsala löscht solche Einträge beim Start selbst, wenn sich seine Signatur geändert hat, und die Einrichtung bietet nach 15 Sekunden „Reparieren“ an.

**Kein Symbol in der Menüleiste?** Menüleisten-Verwalter (iBar, Bartender, Ice …) oder die Kamera-Aussparung verstecken es. Simsala prüft das beim Start und sagt, was zu tun ist – bei iBar stellt es sich auf Wunsch selbst auf „immer anzeigen“. Starten geht immer mit ⌃⌥ Leertaste.

## Bekannte Einschränkungen

- Die App ist nicht von Apple notarisiert (siehe FAQ).
- Die Oberfläche gibt es auf Deutsch und Englisch.
- Vorschläge beruhen auf Regeln und einem KI-Modell und passen nicht immer.
- Simsala braucht weitreichende Rechte (Bedienungshilfen, Bildschirmaufnahme). Gib sie nur, wenn du dem Code vertraust – er liegt komplett hier.
- Ausgewählte Bildschirminhalte gehen an Claude, also an Server von Anthropic. Nutze Simsala nicht für Inhalte, die du nicht teilen darfst.

## Verwendete Komponenten

Simsala nutzt nur Apple-Systembibliotheken (u. a. AppKit, SwiftUI, ScreenCaptureKit, Vision, Speech, EventKit, NaturalLanguage) und keine Bibliotheken Dritter. Die App-Logos in `logos/` gehören ihren Inhabern (siehe Rechtliches).

## Mitmachen

Fehlerberichte, Ideen und Pull Requests sind willkommen – siehe [CONTRIBUTING.md](CONTRIBUTING.md). Sicherheitslücken bitte über [SECURITY.md](SECURITY.md) statt öffentlich melden.

## Rechtliches

- **Inoffiziell.** Simsala steht in keiner Verbindung zu Anthropic, PBC und wird von Anthropic weder unterstützt noch gesponsert.
- **Marken.** „Claude“ und „Claude Code“ sind Marken von Anthropic, PBC. Mac und macOS sind Marken von Apple Inc. Die App-Logos in `logos/` gehören ihren jeweiligen Inhabern; Simsala nutzt sie nur, um anzuzeigen, in welcher App eine Auswahl liegt. Die MIT-Lizenz gilt nur für den Code dieses Repos und gibt keine Rechte an fremden Marken oder Logos.
- **Claude-Nutzung.** Du brauchst einen eigenen API-Key (empfohlen) oder ein eigenes Claude-Konto. Simsala bietet keinen eigenen Claude-Login an und leitet keine Anfragen über fremde Konten. Es gelten die [Nutzungsbedingungen von Anthropic](https://www.anthropic.com/legal) für dein Konto.
- **KI-Antworten.** Antworten und Vorschläge kommen von einem KI-Modell und können falsch, unvollständig oder veraltet sein. Prüf sie, bevor du dich darauf verlässt, sie verschickst oder danach handelst. Simsala ersetzt keine Rechts-, Medizin-, Finanz- oder sonstige Fachberatung.
- **Deine Inhalte, deine Verantwortung.** Du entscheidest, was du auswählst und an Claude schickst. Bildschirminhalte können personenbezogene Daten anderer enthalten (z. B. Nachrichten von Kolleg:innen) – schick nur, was du teilen darfst, und halte dich an die KI-Regeln deines Arbeitgebers.
- **Kosten.** Nutzungskosten bei Anthropic (API-Key oder Claude-Abo) laufen direkt zwischen dir und Anthropic. Simsala verkauft, vermittelt oder bündelt keinen Claude-Zugang.
- **Dienste Dritter.** Was du an Claude schickst, verarbeitet Anthropic nach seinen eigenen Bedingungen und Datenschutzregeln. Links zu anderen Diensten (Google Maps, Lens, Flights, Paketverfolgung …) unterliegen deren Bedingungen. Auf diese Dienste hat Simsala keinen Einfluss und übernimmt dafür keine Verantwortung.
- **Ohne Gewähr.** Kostenloses Hobbyprojekt, bereitgestellt „wie besehen“ (siehe [LICENSE](LICENSE)). Nutzung auf eigene Verantwortung; es gilt die gesetzliche Haftung, soweit sie nicht ausgeschlossen werden kann.
- **Kontakt.** Fragen oder Bedenken, auch zu Marken: bitte ein [Issue](https://github.com/ItsSickRanchez/simsala/issues) eröffnen.

<div align="center"><br><sub>Gemacht mit ✨ und Claude · <a href="LICENSE">MIT-Lizenz</a></sub></div>
