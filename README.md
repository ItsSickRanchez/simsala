# Simsala

**Zeig drauf. Claude macht den Rest.**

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

**Voraussetzungen:** macOS 14 oder neuer, und entweder [Claude Code](https://claude.com/claude-code) (installiert und eingeloggt) oder ein API-Key aus der Claude Console.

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

Simsala hat keinen eigenen Server und kein Tracking. Nur was du auswählst (Text, Bildausschnitt) geht an Claude – über dein eigenes Claude-Konto bzw. deinen API-Key. Bilder werden zuerst lokal mit Apple Vision erkannt. Sensible Dinge wie IBANs prüft Simsala lokal, ohne sie an Claude zu schicken.

## Selbst bauen

```bash
./build.sh            # bauen und nach ~/Applications installieren
./build.sh --no-install
```

Braucht die Xcode Command Line Tools (`xcode-select --install`). Ohne eigenes Signatur-Zertifikat wird ad hoc signiert – dann musst du Bedienungshilfen und Bildschirmaufnahme nach jedem Build neu erlauben. Mit Zertifikat: `SIGN_ID="Name des Zertifikats" ./build.sh`.

## Hinweis

Privates, kostenloses Hobbyprojekt, ohne Gewähr. Kein offizielles Produkt von Anthropic; „Claude“ ist eine Marke von Anthropic. Die App-Logos in `logos/` gehören ihren jeweiligen Inhabern und dienen nur zur Kennzeichnung der jeweiligen App.
