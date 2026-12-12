# Simsala

**Zeig drauf. Claude macht den Rest.**

> **Inoffiziell:** Simsala ist ein unabhängiges Hobbyprojekt und steht in keiner Verbindung zu Anthropic. Es wird von Anthropic weder unterstützt noch gesponsert oder geprüft.

Simsala ist eine kleine Mac-App für die Menüleiste. Shortcut drücken, auf irgendetwas auf dem Bildschirm zeigen – eine Slack-Nachricht, ein Foto, ein Rezept, eine Adresse – und klicken. Daneben öffnet sich ein Chat mit Claude, der schon weiß, worum es geht, und drei passende nächste Schritte vorschlägt.

| Du zeigst auf … | Simsala schlägt vor |
|---|---|
| ein Rezept | ⚡ Einkaufsliste · ⚡ Rezept speichern · Ähnliche Rezepte |
| ein Urlaubsfoto | Wo ist das? · Flüge suchen · ⚡ Reiseidee merken |
| einen langen Slack-Thread | Thread zusammenfassen · To-dos rausziehen · Antwort entwerfen |
| eine Adresse | ⚡ In Maps öffnen · ⚡ Route planen · ⚡ Kopieren |
| eine Fehlermeldung | Fehler lösen · Erklär mir das · Befehl vorschlagen |

⚡ = passiert direkt auf dem Mac, ohne Claude (z. B. Zutaten landen in Apple Erinnerungen).

## Download

Neueste Version unter **[Releases](../../releases/latest)** → `Simsala.zip` laden, entpacken, `Simsala.app` in „Programme“ ziehen. Die Anleitung `Zuerst lesen.txt` liegt bei.

Simsala ist nicht von Apple notarisiert. Beim ersten Start: Systemeinstellungen → Datenschutz & Sicherheit → „Dennoch öffnen“.

**Voraussetzungen:** macOS 14 oder neuer und eine Verbindung zu Claude:

- **Empfohlen: eigener API-Key** aus der [Claude Console](https://platform.claude.com/) – in Simsala unter Einstellungen eintragen. Das ist laut Anthropic der vorgesehene Weg für Tools von Drittanbietern.
- **Alternativ: [Claude Code](https://claude.com/claude-code)**, installiert und mit deinem Claude-Konto eingeloggt. Simsala startet dann das offizielle `claude`-Programm; es sieht oder speichert deine Anmeldung nicht. Anthropic kann die Nutzung von Abos über Drittanbieter-Tools einschränken oder über Nutzungsguthaben abrechnen – Details in Anthropics [Hilfe zum Login](https://support.claude.com/en/articles/13189465-log-in-to-your-claude-account).

## Bedienung

| Taste | Aktion |
|---|---|
| ⌃ ⌥ Leertaste | Simsala starten |
| Klicken | Element auswählen, Chat öffnet sich |
| Shortcut 2× | ganze Seite / ganzes Fenster |
| Ziehen | Bereich auswählen |
| ↑ ↓ / Scrollen | Auswahl größer / kleiner |
| esc | Abbrechen |

Eigene Schnellaktionen legst du in den Einstellungen an.

## Datenschutz

Simsala hat keinen eigenen Server, kein Konto, keine Analytics und kein Tracking. Der Entwickler bekommt keine Daten.

- **An Claude** geht nur, was du auswählst oder fragst (Text, Bildausschnitt) – über das offizielle `claude`-Programm, in das du dich selbst einloggst, oder über deinen eigenen API-Key an `api.anthropic.com`. Dafür gelten die Bedingungen deines Claude-Kontos.
- **Lokal auf dem Mac:** Bilderkennung (Apple Vision), Spracherkennung, Prüfung sensibler Daten wie IBANs, und was Simsala über deine Gewohnheiten lernt (löschbar unter Einstellungen → Simsala-Brain → Alles vergessen).
- **Der API-Key** liegt, falls du einen einträgst, im macOS-Schlüsselbund.
- **Andere Seiten** (z. B. Google Maps, Google Lens, Google Flights) öffnet Simsala nur, wenn du auf eine entsprechende Aktion klickst – in deinem Browser.

**Berechtigungen:** Bedienungshilfen (um zu sehen, worauf du zeigst), Bildschirmaufnahme (Ausschnitt der Auswahl), optional Mikrofon/Spracherkennung, Kalender und Erinnerungen – jeweils nur für die Funktion, für die du sie freigibst.

## Selbst bauen

```bash
./build.sh            # bauen und nach ~/Applications installieren
./build.sh --no-install
```

Braucht die Xcode Command Line Tools (`xcode-select --install`). Ohne eigenes Signatur-Zertifikat wird ad hoc signiert – dann musst du Bedienungshilfen und Bildschirmaufnahme nach jedem Build neu erlauben. Mit Zertifikat: `SIGN_ID="Name des Zertifikats" ./build.sh`.

## Rechtliches

- **Inoffiziell.** Simsala steht in keiner Verbindung zu Anthropic, PBC und wird von Anthropic weder unterstützt noch gesponsert.
- **Marken.** „Claude“ und „Claude Code“ sind Marken von Anthropic, PBC. Mac und macOS sind Marken von Apple Inc. Die App-Logos in `logos/` gehören ihren jeweiligen Inhabern; Simsala nutzt sie nur, um anzuzeigen, in welcher App eine Auswahl liegt. Die MIT-Lizenz gilt nur für den Code dieses Repos und gibt keine Rechte an fremden Marken oder Logos.
- **Claude-Nutzung.** Für Simsala brauchst du einen eigenen API-Key (empfohlen) oder ein eigenes Claude-Konto. Simsala bietet keinen eigenen Claude-Login an und leitet keine Anfragen über fremde Konten. Es gelten die [Nutzungsbedingungen von Anthropic](https://www.anthropic.com/legal) für dein Konto.
- **Ohne Gewähr.** Kostenloses Hobbyprojekt, bereitgestellt „wie besehen“ ohne jede Garantie (siehe [LICENSE](LICENSE)). Nutzung auf eigene Verantwortung. Simsala legt Termine, Erinnerungen o. Ä. nur an, wenn du das auslöst – prüf die Ergebnisse trotzdem.
- **Kontakt.** Fragen, Fehler oder Bedenken (auch zu Marken oder Rechten): bitte ein [Issue](../../issues) eröffnen. Sicherheitslücken bitte nicht öffentlich melden, siehe [SECURITY.md](SECURITY.md).
