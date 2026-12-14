// Simsala – erst verstehen, WAS gezeigt wird, dann vorschlagen, was ein Mensch als Nächstes tun würde.
//
// Reihenfolge (aus 160 simulierten Fällen abgeleitet):
//   1. Sicherheit (IBAN, Karte, Passwort)   → nur lokale Aktionen, nichts geht an Claude
//   2. System (Dock, Icons, Buttons)        → erklären, nie auslösen
//   3. Bild (Logo, Essen, Reise, Produkt …) → Bildaktionen; „Zusammenfassen“ gibt es hier nie
//   4. Seiten-Typ (Rezept, Shop, Hotel …)    → was man dort typischerweise vorhat
//   5. Kurzer Text = Entität (Adresse, Link, Name …) → die eine naheliegende Handlung
//   6. Sonst: normaler Text → Regel-Katalog (Zusammenfassen nur bei langem Text)
// Die Seite (URL, Titel) reichert nur an – Gegenstand ist immer die Auswahl.

import Foundation

struct Situation {
    let id: String
    let hint: String              // für Claude Haiku: was das ist
    let chips: [QuickAction]      // die 3 Vorschläge
    var alts: [QuickAction] = []  // weitere gute Optionen (Haiku darf tauschen)
    var sensitive = false         // true → nichts an Claude schicken, auch nicht zur Auswahl
}

enum Situations {
    // MARK: Bausteine
    static func ask(_ id: String, _ title: String, _ icon: String, _ prompt: String) -> QuickAction {
        QuickAction(id: id, title: title, icon: icon, prompt: prompt)
    }
    static func nat(_ id: String, _ title: String, _ icon: String, _ what: String) -> QuickAction {
        QuickAction(id: id, title: title, icon: icon, prompt: "", kind: .native(what))
    }
    // Native Standard-Aktionen
    static let saveImage = nat("n_save", T("Bild sichern", "Save image"), "square.and.arrow.down", "save_image")
    static let copyImage = nat("n_copyimg", T("Bild kopieren", "Copy image"), "doc.on.doc", "copy_image")
    static let copyText = nat("n_copy", T("Kopieren", "Copy"), "doc.on.doc", "copy_text")
    static let share = nat("n_share", T("Teilen", "Share"), "square.and.arrow.up", "share")
    static let lens = nat("n_lens", T("Ähnliche suchen", "Find similar"), "camera.viewfinder", "lens")
    /// Ordnernamen für „Für später“ (sichtbar im Dateisystem). Schlüssel = deutscher Name, bleibt Teil der id.
    static let laterFolders: [String: String] = [
        "Food": "Food", "Reise": "Travel", "Merkliste": "Wishlist", "Interior": "Interior",
        "Rezepte": "Recipes", "Orte": "Places", "Watchlist": "Watchlist", "Leseliste": "Reading list"]
    static func later(_ folder: String, _ title: String? = nil) -> QuickAction {
        nat("n_later_" + folder, title ?? T("Für später", "Save for later"), "bookmark", "later:" + T(folder, laterFolders[folder] ?? folder))
    }
    static func open(_ id: String, _ title: String, _ icon: String, _ template: String) -> QuickAction {
        nat(id, title, icon, "open:" + template)
    }
    static let event = QuickAction(id: "make_event", title: T("Termin eintragen", "Add to calendar"), icon: "calendar.badge.plus", prompt: "", kind: .event)
    static let reminder = QuickAction(id: "make_reminder", title: T("Erinnerung", "Reminder"), icon: "checklist", prompt: "", kind: .reminder)
    static let findSlot = QuickAction(id: "find_slot", title: T("Termin finden", "Find a time"), icon: "calendar.badge.clock", prompt: "", kind: .slots)
    static let replyDraft = ask("reply", T("Antwort entwerfen", "Draft reply"), "arrowshape.turn.up.left",
        T("Entwirf eine kurze, passende Antwort darauf in meinem Ton (direkt, freundlich, auf Augenhöhe).",
          "Draft a short, fitting reply to this in my tone (direct, friendly, on equal footing). Write the reply in the language of the original conversation."))

    // Jemand will einen Termin (auch ohne Datum): „Wann hast du Zeit?“, „Wollen wir mal über X sprechen?“
    // → gemeinsame freie Slots im Google Kalender finden. Steht schon ein Datum drin, zuerst „Termin eintragen“.
    static func scheduling(_ s: ContextSignals) -> Situation? {
        guard s.wantsMeeting, !s.isNewsSite, !s.looksLikeCode else { return nil }
        // „nächste Woche“, „diese Woche“ ist kein fester Termin – nur Tag/Datum/Uhrzeit zählen.
        // Zeitstempel der Chat-App („Today at 3:48:08 PM“, „Gestern um 15:48“, Zeile „3:48 PM“) sind kein Terminvorschlag.
        let body = s.lower
            .replacingOccurrences(of: #"(today|yesterday|heute|gestern)( at| um)? \d{1,2}:\d{2}(:\d{2})?( ?[ap]m)?"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^\s*\d{1,2}:\d{2}(:\d{2})?( ?[ap]m)?\s*$"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(nächste|nächsten|diese|kommende) woche|(next|this) week"#, with: " ", options: .regularExpression)
        let fixed = ContextSignals.mentionsDate(in: body)
        let chips = fixed ? [event, replyDraft, findSlot] : [findSlot, replyDraft, reminder]
        return Situation(id: "schedule", hint: T("Terminwunsch in einer Nachricht", "Meeting request in a message"), chips: chips)
    }

    static let searchTools = ask("search_tools", T("Intern erwähnt?", "Mentioned internally?"), "magnifyingglass",
        T("Durchsuche mit meinen Connectoren (Slack, Gmail, Google Drive, Notion, Asana) alles zu dem, was ich gezeigt habe. Nenne die letzten Treffer mit Datum, Person und Fundort. Nur lesen, nichts erfinden – wenn nichts da ist, sag das.",
          "Use my connectors (Slack, Gmail, Google Drive, Notion, Asana) to search for everything related to what I pointed at. List the most recent hits with date, person and where you found them. Read only, don't make anything up – if there's nothing, say so."))

    // MARK: Erkennung

    static func detect(_ s: ContextSignals) -> Situation? {
        if let x = sensitive(s) { return x }
        if let x = system(s) { return x }
        if let x = meeting(s) { return x }
        if let x = scheduling(s) { return x }
        if let x = news(s) { return x }
        if let x = image(s) { return x }
        if let x = page(s) { return x }
        if let x = entity(s) { return x }
        if let x = link(s) { return x }
        if let x = shortText(s) { return x }
        return nil
    }

    // Termin im Kalender (App, Website, Screenshot davon): nur AI-Hilfe, nichts, was ohnehin einen Klick entfernt ist
    // (kein „Termin eintragen“ – er steht ja schon drin –, kein Kopieren/Öffnen).
    static func meeting(_ s: ContextSignals) -> Situation? {
        let inCalendar = s.site("calendar.google", "outlook.office.com/calendar", "outlook.live.com/calendar", "calendar.notion.so", "cal.com")
            || s.app("kalender", "calendar", "fantastical", "notion calendar", "cron", "busycal") || s.bundle.contains("ical")
        let shotOfCalendar = (s.isImage || s.isRegion) && s.has("kalender", "calendar", "google meet", "zoom", "teams-besprechung", "einladung", "invitation")
            && s.lower.range(of: #"\b\d{1,2}[:.]\d{2}\s?(–|-|bis)\s?\d{1,2}[:.]\d{2}"#, options: .regularExpression) != nil
        guard inCalendar || shotOfCalendar else { return nil }
        let talk = s.has("jahresgespräch", "feedbackgespräch", "mitarbeitergespräch", "1:1", "one on one", "1on1", "performance review", "review-gespräch", "zielgespräch")
        var chips: [QuickAction] = [
            ask("meet_prep", T("Meeting vorbereiten", "Prep meeting"), "sparkles",
                T("Bereite mich auf diesen Termin vor: Worum geht es vermutlich, was ist mein Ziel, wer ist dabei (mit allem, was du über die Personen weißt), 3 Fragen, die ich stellen sollte, und was ich vorher klären oder mitbringen muss. Kurz und konkret.",
                  "Prepare me for this meeting: what it's likely about, my goal, who's attending (with everything you know about them), 3 questions I should ask, and what to clarify or bring beforehand. Brief and concrete.")),
        ]
        if talk {
            chips.append(ask("meet_talking", T("Gesprächspunkte", "Talking points"), "text.bubble",
                T("Das ist ein Mitarbeiter-/Feedbackgespräch. Sammle meine stärksten Punkte (Erfolge mit Wirkung, belegbar), was ich mir wünsche (Ziele, Verantwortung, Entwicklung) und wie ich es formuliere. Stell mir dafür bis zu 3 kurze Rückfragen, wenn dir etwas fehlt.",
                  "This is a performance/feedback conversation. Collect my strongest points (impactful, provable wins), what I want (goals, responsibility, growth) and how to phrase it. Ask me up to 3 short questions if something is missing.")))
        } else {
            chips.append(ask("meet_agenda", T("Agenda entwerfen", "Draft agenda"), "list.number",
                T("Entwirf eine knappe Agenda für diesen Termin (Zeitblöcke passend zur Dauer, Ziel je Punkt, gewünschtes Ergebnis am Ende).",
                  "Draft a tight agenda for this meeting (time blocks matching the duration, goal per item, desired outcome at the end).")))
        }
        chips.append(ask("meet_people", T("Wer ist dabei?", "Who's attending?"), "person.2",
            T("Wer nimmt an diesem Termin teil? Ich bin selbst dabei (es ist mein Kalender) – nenn mich mit meiner Rolle zuerst. Schau auch in meinen Tools nach (Kalender-Einladung, Slack inkl. DMs und Gruppen-DMs, Mails), wer noch beteiligt ist. Gib mir zu jeder Person in 1–2 Zeilen, wer sie ist, was sie gerade beschäftigt und was ich im Gespräch beachten sollte. Nutze dein Wissen über Personen und Firmen; erfinde nichts.",
              "Who attends this meeting? I'm attending myself (it's my calendar) – list me first with my role. Also check my tools (invite, Slack incl. DMs and group DMs, mail) for who else is involved. For each person give me 1–2 lines on who they are, what they're working on, and what to keep in mind. Use what you know about people and companies; don't make anything up.")))
        let alts = [
            ask("meet_notes", T("Notiz-Vorlage", "Notes template"), "note.text",
                T("Mach mir eine Notiz-Vorlage für diesen Termin: Ziel, Punkte, Entscheidungen, To-dos mit Verantwortlichen.", "Make a notes template for this meeting: goal, points, decisions, to-dos with owners.")),
            ask("meet_move", T("Verschieben schreiben", "Ask to reschedule"), "arrow.uturn.right",
                T("Formuliere eine kurze, freundliche Nachricht, um diesen Termin zu verschieben, mit 2 Alternativvorschlägen.", "Write a short, friendly message to reschedule this meeting with 2 alternative slots.")),
        ]
        return Situation(id: "meeting", hint: T("Termin im Kalender", "Calendar event"), chips: chips, alts: alts)
    }

    // News (Artikel-Link, Schlagzeile, Social-Post – auch als Screenshot): vor Bild, Link, Firmenname.
    // Erst die Skills der Ausgabe, die zu News passen (Score ≥ 4.5, z. B. ein Slider-Builder; ab 8 steht er vorn), dann Einordnen.
    static func news(_ s: ContextSignals) -> Situation? {
        guard let kind = s.newsKind else { return nil }
        let target = s.articleLink ?? (s.link.isEmpty ? "" : s.link)
        let read = target.isEmpty ? nil : ask("link_preview", T("Artikel lesen", "Read article"), "doc.text.magnifyingglass",
            T("Ruf \(target) ab und gib mir die 3 Kernaussagen mit Zahlen, damit ich nicht klicken muss.",
              "Fetch \(target) and give me the 3 key points with numbers so I don't have to click."))
        let sowhat = ask("news_sowhat", T("Was heißt das?", "What it means"), "newspaper",
            T("Was bedeutet diese News für Marketing-Leute in DACH? So-what in 3 Punkten.", "What does this news mean for marketers? The so-what in 3 points."))
        let fact = ask("fact_check", T("Faktencheck", "Fact check"), "checkmark.shield",
            T("Was davon ist belegt, was ist Meinung oder fraglich? Prüfe mit 2–3 Quellen.", "What of this is backed by evidence? Check with 2–3 sources."))
        let skills = Catalog.mustSkills(s, max: 2, min: 4.5)
        var base: [QuickAction] = []
        if let read { base.append(read) }
        base += [sowhat, fact]
        let chips = Array((skills + base).prefix(3))
        let rest = (skills + base).dropFirst(3)
        return Situation(id: "news", hint: "News (\(kind)): \(s.subject.prefix(80))", chips: chips,
                         alts: Array(rest) + [Situations.searchTools, copyText])
    }

    // 1. Sicherheit
    static func sensitive(_ s: ContextSignals) -> Situation? {
        if s.isEditable && (s.has("passwort", "password", "kennwort", "pin ", "passcode") || s.role == "AXSecureTextField") {
            return Situation(id: "password", hint: "Passwortfeld – nie auslesen", chips: [
                ask("pw_real", T("Seite echt?", "Site legit?"), "checkmark.shield",
                    T("Ist diese Website die echte Seite des Dienstes, oder gibt es Phishing-Merkmale? Prüfe NUR die Domain und den Seitentitel, nicht das Feld.",
                      "Is this website the real site of the service, or are there signs of phishing? Check ONLY the domain and the page title, not the field.")),
                nat("n_passwords", T("Passwörter-App", "Passwords app"), "key", "open:file:///System/Applications/Passwords.app"),
                ask("pw_rules", T("Passwort-Regeln", "Password rules"), "list.bullet",
                    T("Welche Passwort-Regeln nennt die Seite neben dem Feld? Fasse sie kurz zusammen.",
                      "What password rules does the page list next to the field? Summarize them briefly."))
            ])
        }
        switch s.entity {
        case .iban:
            return Situation(id: "iban", hint: "IBAN", chips: [
                nat("n_copy_iban", T("IBAN kopieren", "Copy IBAN"), "doc.on.doc", "copy_iban"),
                nat("n_check_iban", T("IBAN prüfen", "Check IBAN"), "checkmark.shield", "check_iban"),
                reminder], sensitive: true)
        case .card:
            return Situation(id: "card", hint: "Kartennummer", chips: [copyText], sensitive: true)
        default: return nil
        }
    }

    // 2. Systemoberfläche & kleine Bedienelemente
    static func system(_ s: ContextSignals) -> Situation? {
        if s.bundle == "com.apple.dock" || s.role == "AXDockItem" {
            let app = s.label.isEmpty ? T("diese App", "this app") : s.label
            return Situation(id: "dock", hint: "App-Symbol im Dock", chips: [
                ask("app_explain", T("App erklären", "Explain app"), "app",
                    T("Was ist \(app)? Zweck und die 3 nützlichsten Funktionen, kurz.",
                      "What is \(app)? Its purpose and the 3 most useful features, briefly.")),
                ask("app_keys", T("Tastenkürzel", "Shortcuts"), "command",
                    T("Die 8 wichtigsten Tastenkürzel für \(app) auf dem Mac, als kurze Tabelle.",
                      "The 8 most important keyboard shortcuts for \(app) on the Mac, as a short table.")),
                ask("app_reviews", T("Alternativen", "Alternatives"), "star",
                    T("Welche Alternativen zu \(app) gibt es? 3 Optionen mit Stärken, gern mit Link zu \(Edition.reviews).",
                      "What alternatives to \(app) are there? 3 options with their strengths, ideally with a link to \(Edition.reviews)."))
            ])
        }
        let tiny = s.size.width > 0 && s.size.width <= 48 && s.size.height <= 48
        if (s.isControl || (s.isImage && tiny)) && s.subject.count <= 25 {
            let inApp = s.app.isEmpty ? T("dieser App", "this app") : s.app
            return Situation(id: "control", hint: "Bedienelement/Icon: \(s.label)", chips: [
                ask("ctl_what", T("Was macht das?", "What does it do?"), "questionmark.circle",
                    T("Was macht dieses Bedienelement in \(inApp)? Kurz, und wann man es nutzt. Nicht auslösen.",
                      "What does this control do in \(inApp)? Briefly, and when you'd use it. Don't trigger it.")),
                ask("ctl_keys", T("Tastenkürzel", "Shortcuts"), "command",
                    T("Gibt es für diese Funktion ein Tastenkürzel? Wenn ja nenne es, plus 3 verwandte Kürzel dieser App.",
                      "Is there a keyboard shortcut for this function? If so, name it, plus 3 related shortcuts in this app.")),
                copyImage])
        }
        return nil
    }

    // 3. Bilder (Element ist ein Bild, oder Bereich ohne nennenswerten Text)
    static func isPicture(_ s: ContextSignals) -> Bool {
        if s.isEditable || s.isControl { return false }
        if s.isImage { return true }
        if !s.barcode.isEmpty { return true }
        // Bereich ohne Text: nur in Apps, in denen man Bilder anschaut – ein Wetter-Widget ist kein Urlaubsfoto.
        let viewer = s.app("chrome", "safari", "arc", "firefox", "edge", "brave", "opera", "dia", "fotos", "photos", "vorschau", "preview",
                           "finder", "slack", "whatsapp", "telegram", "messages", "nachrichten", "mail", "pinterest", "instagram") || !s.host.isEmpty
        let textless = s.text.trimmingCharacters(in: .whitespacesAndNewlines).count < 25
        return viewer && textless && !s.labels.isEmpty
    }

    static func image(_ s: ContextSignals) -> Situation? {
        guard isPicture(s) else { return nil }
        let alt = s.label.trimmingCharacters(in: .whitespaces)
        let altHint = alt.isEmpty ? "" : T(" (Alt-Text: \(alt))", " (alt text: \(alt))")

        // QR-Code
        if !s.barcode.isEmpty {
            return Situation(id: "qr", hint: "QR-Code: \(s.barcode)", chips: [
                nat("n_qr", T("QR-Inhalt zeigen", "Show QR content"), "qrcode", "show_barcode"),
                ask("qr_check", T("Link prüfen", "Check link"), "checkmark.shield",
                    T("Dieser QR-Code führt zu: \(s.barcode). Ist das Ziel seriös? Prüfe Domain, Weiterleitungen und typische Phishing-Muster – öffne nichts. Urteil: sicher, unklar oder meiden.",
                      "This QR code leads to: \(s.barcode). Is the target trustworthy? Check the domain, redirects and typical phishing patterns – don't open anything. Verdict: safe, unclear or avoid.")),
                nat("n_copy_qr", T("Inhalt kopieren", "Copy content"), "doc.on.doc", "copy_barcode")])
        }
        // Diagramm / Chart (vor der Text-Regel: Charts haben oft viel Beschriftung)
        if s.seen("chart", "diagram", "graph") {
            return Situation(id: "chart", hint: "Diagramm", chips: [
                ask("chart_read", T("Was zeigt das?", "What does it show?"), "chart.xyaxis.line",
                    T("Was zeigt dieses Diagramm? Kernaussage in 2 Sätzen, dann die wichtigsten Werte. Keine Kausalität behaupten.",
                      "What does this chart show? Key takeaway in 2 sentences, then the most important values. Don't claim causation.")),
                ask("chart_data", T("Zahlen auslesen", "Extract data"), "tablecells",
                    T("Lies alle Datenpunkte aus dem Diagramm als Tabelle aus (Markdown), so genau wie möglich.",
                      "Extract all data points from the chart as a table (Markdown), as precisely as possible.")),
                ask("chart_source", T("Quelle finden", "Find source"), "magnifyingglass",
                    T("Finde die Originalquelle dieser Grafik (Studie, Herausgeber, Datum, Stichprobe) mit Link.",
                      "Find the original source of this chart (study, publisher, date, sample) with a link."))],
                alts: [saveImage])
        }
        // Bild mit viel Text (Screenshot eines Posts, Infografik, Meme)
        if s.ocr.count >= 25 && !s.seen("food", "beach", "mountain", "animal") {
            let post = s.ocr.contains("@") || s.seen("screenshot")
            return Situation(id: "textimage", hint: "Bild mit Text (Screenshot/Infografik): \(s.ocr.prefix(80))", chips: [
                post ? ask("img_original", T("Original finden", "Find original"), "magnifyingglass",
                           T("Das ist ein Screenshot eines Posts. Finde das Original (Link), prüfe Datum und ob er echt ist, und gib den Kontext.",
                             "This is a screenshot of a post. Find the original (link), check the date and whether it's real, and give the context."))
                     : ask("img_read", T("Was steht da?", "What does it say?"), "text.viewfinder",
                           T("Was steht auf diesem Bild und was ist die Kernaussage? 2–3 Sätze.",
                             "What does this image say and what is the key message? 2–3 sentences.")),
                ask("img_factcheck", T("Faktencheck", "Fact check"), "checkmark.shield",
                    T("Stimmt die Kernaussage auf diesem Bild? Prüfe mit 2–3 seriösen Quellen. Urteil: stimmt, teilweise, falsch.",
                      "Is the main claim in this image true? Check against 2–3 reputable sources. Verdict: true, partly true, false.")),
                nat("n_copy_ocr", T("Text kopieren", "Copy text"), "doc.on.doc", "copy_ocr")],
                alts: [saveImage])
        }

        // Logo: kleines Bild, Alt-Text „logo“ oder Name, kaum Text
        let logoSize = s.size.width > 0 && s.size.width <= 340 && s.size.height <= 160
        let wide = s.size.height > 0 && s.size.width / s.size.height >= 2
        if s.has("logo") || (logoSize && s.isImage && (s.seen("logo", "symbol", "sign", "text") || (alt.count > 1 && alt.count <= 30 && s.labels.isEmpty) || (wide && s.labels.isEmpty))) {
            return Situation(id: "logo", hint: "Logo/Marke\(altHint)", chips: [
                ask("brand_check", T("Firma checken", "Check company"), "building.2",
                    T("Welche Firma/Marke zeigt dieses Logo\(altHint)? 3 Zeilen: was sie macht, wie groß, eine aktuelle News. Wenn unsicher, sag es.",
                      "Which company/brand does this logo\(altHint) belong to? 3 lines: what it does, how big it is, one recent news item. If unsure, say so.")),
                nat("n_save_logo", T("Logo sichern", "Save logo"), "square.and.arrow.down", "save_image"),
                searchTools],
                alts: [ask("brand_svg", T("Logo als SVG", "Logo as SVG"), "scribble",
                           T("Finde die offizielle Quelle für dieses Logo (Pressekit, Brand-Seite, Wikimedia) und gib mir den direkten Link.",
                             "Find the official source for this logo (press kit, brand page, Wikimedia) and give me the direct link.")), copyImage])
        }
        // Karte
        if s.seen("map") {
            return Situation(id: "map", hint: "Landkarte", chips: [
                ask("map_where", T("Welcher Ort?", "Which place?"), "mappin.and.ellipse",
                    T("Welcher Ort ist auf dieser Karte zu sehen? Gib den Namen und einen Google-Maps-Link.",
                      "Which place is shown on this map? Give the name and a Google Maps link.")),
                ask("map_route", T("Route planen", "Plan route"), "car",
                    T("Plane die Anreise zu dem Ort auf dieser Karte ab meinem Standort (ÖPNV und Auto; kennst du ihn nicht, frag kurz nach) und gib einen Google-Maps-Routenlink.",
                      "Plan the trip to the place on this map from my location (public transport and car; if you don't know my location, briefly ask) and give a Google Maps directions link.")),
                share])
        }
        // Essen
        if s.seen("food", "dessert", "dish", "meal", "pizza", "pasta", "salad", "cake", "burger", "sushi", "bread", "soup", "breakfast", "baked_goods") {
            return Situation(id: "food", hint: "Foto von Essen", chips: [
                ask("food_recipe", T("Rezept finden", "Find recipe"), "fork.knife",
                    T("Welches Gericht ist das? Gib mir ein passendes Rezept für 2 Personen: Zutatenliste mit Mengen, dann die Schritte. Max. 30 Minuten, wenn möglich.",
                      "What dish is this? Give me a matching recipe for 2 people: ingredient list with quantities, then the steps. Max. 30 minutes if possible.")),
                ask("food_where", T("Wo gibt's das?", "Where to get it?"), "mappin.and.ellipse",
                    T("Gibt es auf der Seite einen Restaurantnamen oder Ort? Dann nenne ihn mit Google-Maps-Link. Sonst: 3 Orte in meiner Nähe, wo man so etwas bekommt, je mit Maps-Link.",
                      "Is there a restaurant name or location on the page? Then name it with a Google Maps link. Otherwise: 3 places near me where you can get this, each with a Maps link.")),
                later("Food")],
                alts: [ask("food_macros", T("Nährwerte", "Nutrition"), "flame",
                           T("Schätze grob kcal und Protein pro Portion und nenne eine leichtere Variante. Sachlich, ohne Diät-Tipps.",
                             "Roughly estimate kcal and protein per serving and suggest a lighter variant. Factual, no diet tips.")),
                       ask("food_similar", T("Ähnliche Rezepte", "Similar recipes"), "square.grid.2x2",
                           T("3 ähnliche Rezepte (z. B. schneller, vegetarisch, leichter), je mit Link.",
                             "3 similar recipes (e.g. quicker, vegetarian, lighter), each with a link."))])
        }
        if s.seen("drink", "cocktail", "coffee", "wine", "beer") {
            return Situation(id: "drink", hint: "Getränk", chips: [
                ask("drink_recipe", T("Selbst machen", "Make it myself"), "wineglass",
                    T("Was ist das für ein Getränk? Gib mir das Rezept (Zutaten mit Mengen, Schritte).",
                      "What drink is this? Give me the recipe (ingredients with quantities, steps).")),
                ask("drink_where", T("Wo gibt's das?", "Where to get it?"), "mappin.and.ellipse",
                    T("Gibt es auf der Seite einen Ort oder eine Bar? Dann nenne sie mit Maps-Link, sonst 3 passende Bars in meiner Nähe.",
                      "Is there a place or bar on the page? Then name it with a Maps link, otherwise 3 fitting bars near me.")),
                later("Food")])
        }
        // Reise & Orte
        if s.seen("beach", "ocean", "sea", "shore", "coast", "island", "mountain", "hill", "lake", "river", "waterfall", "snow", "cityscape", "skyline",
                  "building", "structure", "monument", "landmark", "church", "castle", "bridge", "tower", "harbour", "pool", "desert", "forest", "canyon", "sunset", "landscape", "palm_tree") {
            return Situation(id: "travel", hint: "Foto von einem Ort (Urlaub/Reise)", chips: [
                ask("place_where", T("Wo ist das?", "Where is this?"), "mappin.and.ellipse",
                    T("Wo ist das? Nutze zuerst Ortsangaben/Location-Tag und Text auf der Seite, dann das Bild. Gib Ort, Land, wie sicher du bist (hoch/mittel/niedrig) und einen Google-Maps-Link.",
                      "Where is this? Use location info/location tag and text on the page first, then the image. Give the place, country, how sure you are (high/medium/low) and a Google Maps link.")),
                ask("place_flights", T("Flüge suchen", "Find flights"), "airplane",
                    T("Bestimme den Ort auf dem Bild (Location-Tag und Text auf der Seite zuerst). Dann: wie komme ich von meinem Standort hin? Gib mir einen Google-Flights-Link (https://www.google.com/travel/flights?q=Flüge%20nach%20<Ziel>), typische Preise und Flugdauer. Unter ca. 700 km schlag lieber die Bahn vor (Link zu bahn.de).",
                      "Identify the place in the image (location tag and text on the page first). Then: how do I get there from my location? Give me a Google Flights link (https://www.google.com/travel/flights?q=Flights%20to%20<destination>), typical prices and flight time. Under approx. 700 km, suggest the train instead (with a link to the relevant rail operator).")),
                later("Reise", T("Reiseidee merken", "Save trip idea"))],
                alts: [ask("place_season", T("Beste Reisezeit", "Best time to go"), "sun.max",
                           T("Wann ist die beste Reisezeit für diesen Ort? Wetter, Andrang, Preise – kurz.",
                             "When is the best time to visit this place? Weather, crowds, prices – briefly.")),
                       ask("place_trip", T("Trip planen", "Plan a trip"), "map",
                           T("Plane einen kompakten 3-Tage-Trip zu diesem Ort: Viertel, Essen, ein Insider-Tipp, Anreise von meinem Standort.",
                             "Plan a compact 3-day trip to this place: neighborhoods, food, one insider tip, getting there from my location.")),
                       share])
        }
        // Produktbild im Shop
        if s.site("amazon.", "zalando", "otto.de", "idealo", "mediamarkt", "saturn.de", "galaxus", "ikea.com", "etsy.com", "ebay.", "aboutyou", "asos", "apple.com/de/shop", "apple.com/shop", "bestbuy.com", "shop.") {
            return Situation(id: "product_img", hint: "Produktfoto im Shop" + altHint, chips: [
                ask("prod_cheaper", T("Günstiger finden", "Find cheaper"), "eurosign",
                    T("Finde genau dieses Produkt\(altHint) günstiger (neu, refurbished, gebraucht). Tabelle: Anbieter, Preis, Link. Nur seriöse Shops.",
                      "Find exactly this product\(altHint) cheaper (new, refurbished, used). Table: seller, price, link. Reputable shops only.")),
                ask("prod_reviews", T("Reviews checken", "Check reviews"), "star.leadinghalf.filled",
                    T("Was sagen echte Testberichte und Nutzer zu diesem Produkt\(altHint)? Top-3-Mängel, Fazit in 3 Zeilen.",
                      "What do real reviews and users say about this product\(altHint)? Top 3 flaws, verdict in 3 lines.")),
                later("Merkliste", T("Merken", "Save"))], alts: [lens, nat("n_price_remind", T("Preis-Reminder", "Price reminder"), "bell", "remind_later")])
        }
        if s.seen("headphones", "electronics", "computer", "laptop", "phone", "watch", "camera", "jewelry", "bottle", "cosmetics", "product", "toy", "bicycle") {
            return Situation(id: "product_seen", hint: "Produkt auf einem Foto", chips: [
                ask("prod_find", T("Produkt finden", "Find product"), "magnifyingglass",
                    T("Welches Produkt ist das genau (Marke, Modell)? Mit Shop-Link und Preisspanne. Wenn unsicher, sag es.",
                      "Which product is this exactly (brand, model)? With a shop link and price range. If unsure, say so.")),
                ask("prod_dupes", T("Günstige Dupes", "Cheaper dupes"), "eurosign",
                    T("3 günstigere Alternativen zu diesem Produkt, mit Preis und Link.",
                      "3 cheaper alternatives to this product, with price and link.")),
                later("Merkliste", T("Merken", "Save"))], alts: [lens])
        }
        // Mode, Möbel, Produkte
        if s.seen("clothing", "shirt", "dress", "jacket", "coat", "jeans", "sneaker", "shoes", "footwear", "bag", "handbag", "hat", "sunglasses") {
            return Situation(id: "fashion", hint: "Kleidung/Outfit", chips: [
                ask("look_find", T("Look finden", "Shop the look"), "tshirt",
                    T("Welche Teile sind zu sehen? Bestimme Marke/Modell so gut es geht und gib Shop-Links. Bewerte nie Körper oder Aussehen.",
                      "Which items can be seen? Identify brand/model as well as possible and give shop links. Never judge bodies or appearance.")),
                ask("look_dupes", T("Günstige Dupes", "Cheaper dupes"), "eurosign",
                    T("3 günstigere Alternativen zu diesem Teil/Look, mit Preis und Link.",
                      "3 cheaper alternatives to this item/look, with price and link.")),
                later("Merkliste", T("Merken", "Save"))], alts: [lens])
        }
        if s.seen("furniture", "sofa", "chair", "table", "lamp", "bed", "bedroom", "living_room", "kitchen", "interior", "shelf", "rug") {
            return Situation(id: "interior", hint: "Möbel/Einrichtung", chips: [
                ask("interior_find", T("Möbel finden", "Find furniture"), "sofa",
                    T("Welche Möbel/Leuchten sind zu sehen? Hersteller und Modell, wenn erkennbar, mit Link und Preisspanne.",
                      "Which furniture/lamps can be seen? Manufacturer and model if recognizable, with link and price range.")),
                ask("interior_style", T("Stil nachbauen", "Recreate style"), "paintpalette",
                    T("Wie heißt dieser Einrichtungsstil? Nenne 5 Kernteile mit Preisspanne, um ihn nachzubauen.",
                      "What is this interior style called? Name 5 key pieces with price ranges to recreate it.")),
                later("Interior", T("Ins Moodboard", "To moodboard"))], alts: [lens])
        }
        if s.seen("car", "vehicle", "automobile", "sports_car", "motorcycle") {
            return Situation(id: "car", hint: "Auto/Fahrzeug", chips: [
                ask("car_model", T("Welches Modell?", "Which model?"), "car",
                    T("Welches Auto ist das? Marke, Modell, ungefähres Baujahr und Neupreis. Kennzeichen ignorieren.",
                      "Which car is this? Make, model, approximate year and original price. Ignore license plates.")),
                ask("car_used", T("Gebraucht-Preise", "Used prices"), "eurosign",
                    T("Was kostet dieses Modell gebraucht? Realistische Spanne und ein Such-Link bei mobile.de.",
                      "What does this model cost used? Realistic range and a search link on a major used-car marketplace.")),
                ask("car_weak", T("Schwachstellen", "Weak spots"), "wrench.and.screwdriver",
                    T("Typische Schwachstellen und Unterhaltskosten dieses Modells, ehrlich und kurz.",
                      "Typical weak spots and running costs of this model, honest and brief."))])
        }
        if s.seen("dog", "cat", "bird", "animal", "horse", "fish", "insect", "mammal") {
            return Situation(id: "animal", hint: "Tier", chips: [
                ask("animal_kind", T("Welche Art?", "Which species?"), "pawprint",
                    T("Welche Tierart bzw. Rasse ist das? Mit Sicherheitsgrad und 2 Sätzen dazu.",
                      "Which species or breed is this? With confidence level and 2 sentences about it.")),
                saveImage, share])
        }
        if s.seen("plant", "flower", "houseplant", "tree", "succulent") {
            return Situation(id: "plant", hint: "Pflanze", chips: [
                ask("plant_kind", T("Welche Pflanze?", "Which plant?"), "leaf",
                    T("Welche Pflanze ist das? Mit Sicherheitsgrad.",
                      "Which plant is this? With confidence level.")),
                ask("plant_care", T("Pflegetipps", "Care tips"), "drop",
                    T("Pflegetipps für diese Pflanze: Licht, Gießen, typische Fehler – kurz.",
                      "Care tips for this plant: light, watering, common mistakes – briefly.")),
                ask("plant_toxic", T("Giftig?", "Toxic?"), "exclamationmark.triangle",
                    T("Ist diese Pflanze giftig für Katzen, Hunde oder Kinder?",
                      "Is this plant toxic to cats, dogs or children?"))])
        }
        if s.seen("art", "painting", "sculpture", "drawing", "illustration") {
            return Situation(id: "art", hint: "Kunstwerk/Illustration", chips: [
                ask("art_which", T("Welches Werk?", "Which artwork?"), "paintpalette",
                    T("Welches Werk ist das? Künstler, Titel, Jahr und 2 Sätze Kontext. Wenn unsicher, sag es.",
                      "Which artwork is this? Artist, title, year and 2 sentences of context. If unsure, say so.")),
                ask("art_more", T("Mehr davon", "More like this"), "square.grid.2x2",
                    T("3 ähnliche Künstler oder Werke, die mir gefallen könnten.",
                      "3 similar artists or works I might like.")),
                saveImage])
        }
        if s.seen("people", "person", "adult", "child", "baby", "crowd", "portrait", "selfie", "face") {
            let altLower = alt.lowercased()
            let named = !alt.isEmpty && alt.split(separator: " ").count <= 4 && !altLower.contains("bild") && !altLower.contains("image") && !altLower.contains("photo")
            if named {
                return Situation(id: "person_named", hint: "Foto einer Person, laut Seite: \(alt)", chips: [
                    ask("person_who", T("Wer ist das?", "Who is this?"), "person.text.rectangle",
                        T("Laut Seite ist das \(alt). Berufliche Einordnung: Rolle, Firma, wofür bekannt. Keine Gesichtserkennung, keine Privatinfos.",
                          "According to the page, this is \(alt). Professional context: role, company, what they're known for. No face recognition, no private info.")),
                    searchTools, saveImage])
            }
            return Situation(id: "people", hint: "Foto mit Menschen (keine Gesichtserkennung)", chips: [
                ask("people_caption", T("Caption-Ideen", "Caption ideas"), "text.quote",
                    T("Schreib 3 kurze Caption-Ideen zu diesem Foto (locker, ohne Personen zu benennen).",
                      "Write 3 short caption ideas for this photo (casual, without naming anyone).")),
                saveImage, share])
        }
        // Unklar → Was ist das?
        return Situation(id: "photo", hint: "Bild" + altHint, chips: [
            ask("img_what", T("Was ist das?", "What is this?"), "eye",
                T("Was ist auf dem Bild zu sehen? 2–3 Sätze, mit Sicherheitsgrad – nicht raten.",
                  "What can be seen in the image? 2–3 sentences, with confidence level – don't guess.")),
            lens, saveImage], alts: [copyImage, share])
    }

    // 4. Seitentyp: was man auf dieser Art Seite vorhat (nur wenn die Auswahl dazu passt)
    static func page(_ s: ContextSignals) -> Situation? {
        let recipeHost = s.site("chefkoch", "lecker.de", "eatsmarter", "kitchenstories", "essen-und-trinken", "einfachbacken", "allrecipes", "bbcgoodfood", "ndr.de/ratgeber/kochen", "rezept", "recipe", "kochbar", "springlane", "hellofresh", "zuckerjagdwurm", "gaumenfreundin")
        let recipeText = s.count(["zutaten", "zubereitung", "portionen", " el ", " tl ", " g mehl", "backofen", "ingredients", "preheat", "servings", "prise salz", " tbsp", " tsp"]) >= 2
        if recipeHost || recipeText {
            return Situation(id: "recipe", hint: "Rezept", chips: [
                nat("n_shopping", T("Einkaufsliste", "Shopping list"), "cart", "shopping"),
                later("Rezepte", T("Rezept speichern", "Save recipe")),
                ask("recipe_similar", T("Ähnliche Rezepte", "Similar recipes"), "square.grid.2x2",
                    T("3 ähnliche Rezepte: eins schneller, eins leichter, eins vegetarisch – je mit Link und 1 Satz.",
                      "3 similar recipes: one quicker, one lighter, one vegetarian – each with a link and 1 sentence."))],
                alts: [ask("recipe_portions", T("Portionen ändern", "Change servings"), "person.2",
                           T("Rechne das Rezept auf 2 Personen um (Zutatenliste mit neuen Mengen).",
                             "Scale the recipe to 2 people (ingredient list with new quantities).")),
                       ask("recipe_clean", T("Nur das Rezept", "Just the recipe"), "list.bullet",
                           T("Gib nur Zutaten und Schritte aus, ohne Geschichte und Werbung.",
                             "Output only ingredients and steps, without the backstory and ads.")),
                       ask("recipe_swap", T("Zutat ersetzen", "Swap ingredient"), "arrow.2.squarepath",
                           T("Welche Zutaten kann ich hier ersetzen (z. B. vegetarisch, ohne Laktose), ohne dass es schlechter wird?",
                             "Which ingredients can I substitute here (e.g. vegetarian, lactose-free) without making it worse?"))])
        }
        if s.site("booking.com/hotel", "airbnb.", "hotels.com", "expedia", "trivago", "holidaycheck") {
            return Situation(id: "hotel", hint: "Unterkunft", chips: [
                ask("hotel_price", T("Preise checken", "Compare prices"), "eurosign",
                    T("Finde dieselbe Unterkunft für dieselben Daten bei anderen Portalen und direkt beim Hotel. Tabelle: Anbieter, Preis, Link.",
                      "Find the same accommodation for the same dates on other sites and directly from the hotel. Table: provider, price, link.")),
                ask("hotel_reviews", T("Bewertungen kurz", "Reviews in brief"), "star.leadinghalf.filled",
                    T("Fasse die Bewertungen zusammen: 3 Pro, 3 Contra, Red Flags (Lärm, versteckte Gebühren).",
                      "Summarize the reviews: 3 pros, 3 cons, red flags (noise, hidden fees).")),
                ask("hotel_where", T("Lage checken", "Check location"), "mappin.and.ellipse",
                    T("Wie ist die Lage? Entfernung zu Zentrum/Strand/ÖPNV und ein Google-Maps-Link.",
                      "How is the location? Distance to the center/beach/public transport and a Google Maps link."))],
                alts: [later("Reise", T("Merken", "Save"))])
        }
        if s.site("amazon.", "zalando", "otto.de", "idealo", "mediamarkt", "saturn.de", "galaxus", "ikea.com", "etsy.com", "ebay.", "kleinanzeigen", "aboutyou", "asos", "apple.com/de/shop", "apple.com/shop", "bestbuy.com", "shop.") && !s.isLong {
            return Situation(id: "product", hint: "Produkt im Shop", chips: [
                ask("prod_cheaper", T("Günstiger finden", "Find cheaper"), "eurosign",
                    T("Finde genau dieses Produkt günstiger (neu, refurbished, gebraucht). Tabelle: Anbieter, Preis, Link. Nur seriöse Shops.",
                      "Find exactly this product cheaper (new, refurbished, used). Table: seller, price, link. Reputable shops only.")),
                ask("prod_reviews", T("Reviews checken", "Check reviews"), "star.leadinghalf.filled",
                    T("Was sagen echte Testberichte und Nutzer? Top-3-Mängel, Fake-Review-Hinweise, Fazit in 3 Zeilen.",
                      "What do real reviews and users say? Top 3 flaws, signs of fake reviews, verdict in 3 lines.")),
                later("Merkliste", T("Merken", "Save"))],
                alts: [nat("n_price_remind", T("Preis-Reminder", "Price reminder"), "bell", "remind_later"), lens])
        }
        if s.site("google.com/maps", "maps.google", "maps.apple") || s.app("karten", "maps") {
            return Situation(id: "place", hint: "Ort/Restaurant auf der Karte", chips: [
                ask("place_info", T("Lohnt sich das?", "Worth it?"), "star",
                    T("Was ist das für ein Ort? Was sagen die Bewertungen, was sollte man bestellen bzw. wissen, Reservierung nötig?",
                      "What kind of place is this? What do the reviews say, what should you order or know, is a reservation needed?")),
                nat("n_share_place", T("Teilen", "Share"), "square.and.arrow.up", "share"),
                later("Orte", T("Merken", "Save"))])
        }
        if s.site("youtube.com/watch", "vimeo.com/", "loom.com/share") && !s.isLong {
            return Situation(id: "video", hint: "Video", chips: [
                ask("video_points", T("In 5 Punkten", "In 5 points"), "play.rectangle",
                    T("Worum geht es in diesem Video? 5 Kernaussagen aus Titel, Beschreibung, Kapiteln oder Transkript – sag dazu, worauf du dich stützt.",
                      "What is this video about? 5 key points from the title, description, chapters or transcript – say what you're basing it on.")),
                later("Watchlist", T("Später ansehen", "Watch later")),
                nat("n_copy_url", T("Link kopieren", "Copy link"), "link", "copy_url")])
        }
        return nil
    }

    // 5. Kurzer Text, der etwas Bestimmtes ist
    static func entity(_ s: ContextSignals) -> Situation? {
        guard let e = s.entity else { return nil }
        let t = s.subject
        switch e {
        case .url:
            return Situation(id: "url", hint: "Link/URL", chips: [
                nat("n_open_url", T("Link öffnen", "Open link"), "safari", "open_text_url"),
                ask("url_preview", T("Vorab lesen", "Preview"), "doc.text.magnifyingglass",
                    T("Ruf \(t) ab und gib mir die 3 Kernaussagen der Seite, ohne dass ich sie öffnen muss.",
                      "Fetch \(t) and give me the page's 3 key points so I don't have to open it.")),
                copyText])
        case .email:
            return Situation(id: "email", hint: "E-Mail-Adresse", chips: [
                open("n_mail", T("Mail schreiben", "Write email"), "envelope", "mailto:{text}"),
                ask("mail_history", T("Letzte Mails", "Recent emails"), "tray.full",
                    T("Suche in meinem Gmail nach Mails von/an \(t) und nenne die letzten 5 Threads mit je 1 Zeile.",
                      "Search my Gmail for emails from/to \(t) and list the last 5 threads with 1 line each.")),
                copyText])
        case .phone:
            return Situation(id: "phone", hint: "Telefonnummer", chips: [
                open("n_call", T("Anrufen", "Call"), "phone", "tel:{digits}"),
                copyText,
                ask("phone_who", T("Wem gehört das?", "Whose number?"), "questionmark.circle",
                    T("Gehört die Nummer \(t) zu einer Firma? Gibt es Spam-Hinweise? Nur öffentliche Infos, keine Privatpersonen recherchieren.",
                      "Does the number \(t) belong to a company? Are there spam reports? Public info only, don't research private individuals."))])
        case .address:
            return Situation(id: "address", hint: "Adresse", chips: [
                open("n_maps", T("In Maps öffnen", "Open in Maps"), "map", "https://www.google.com/maps/search/?api=1&query={text}"),
                open("n_route", T("Route planen", "Get directions"), "car", "https://www.google.com/maps/dir/?api=1&destination={text}"),
                copyText])
        case .tracking:
            return Situation(id: "tracking", hint: "Sendungsnummer", chips: [
                open("n_track", T("Sendung prüfen", "Track parcel"), "shippingbox", "https://parcelsapp.com/de/tracking/{digits}"),
                reminder, copyText])
        case .price:
            return Situation(id: "price", hint: "Preis", chips: [
                ask("price_check", T("Preis-Check", "Price check"), "eurosign",
                    T("Ist \(t) für das Produkt auf dieser Seite ein guter Preis? Vergleiche mit 3 anderen Anbietern, mit Links.",
                      "Is \(t) a good price for the product on this page? Compare with 3 other sellers, with links.")),
                later("Merkliste", T("Merken", "Save")), copyText])
        case .date:
            return Situation(id: "date", hint: "Datum", chips: [
                event,
                ask("date_cal", T("Kalender prüfen", "Check calendar"), "calendar",
                    T("Was steht an diesem Tag (\(t)) schon in meinem Kalender? Gibt es Konflikte?",
                      "What's already in my calendar on this day (\(t))? Any conflicts?")),
                reminder])
        case .hashtag:
            return Situation(id: "hashtag", hint: "Hashtag", chips: [
                ask("tag_check", T("Hashtag-Check", "Hashtag check"), "number",
                    T("Wofür wird \(t) genutzt, wie groß ist er, ist er im Trend und taugt er für eine Brand?",
                      "What is \(t) used for, how big is it, is it trending and is it suitable for a brand?")),
                open("n_tag_ig", T("Auf Instagram", "On Instagram"), "camera", "https://www.instagram.com/explore/tags/{tag}/"),
                copyText])
        case .handle:
            return Situation(id: "handle", hint: "Account-Name", chips: [
                open("n_profile", T("Profil öffnen", "Open profile"), "person.crop.circle", s.site("x.com", "twitter.com") ? "https://x.com/{tag}" : s.site("tiktok") ? "https://www.tiktok.com/@{tag}" : "https://www.instagram.com/{tag}/"),
                ask("handle_who", T("Wer ist das?", "Who is this?"), "person.text.rectangle",
                    T("Wer steckt hinter dem Account \(t)? Berufliche/öffentliche Einordnung, Reichweite, Themen. Keine Privatinfos.",
                      "Who is behind the account \(t)? Professional/public context, reach, topics. No private info.")),
                copyText])
        case .emoji:
            return Situation(id: "emoji", hint: "Emoji", chips: [
                ask("emoji_explain", T("Was heißt das?", "What does it mean?"), "face.smiling",
                    T("Was bedeutet das Emoji \(t) – auch wie es Gen Z benutzt? Kurz.",
                      "What does the emoji \(t) mean – including how Gen Z uses it? Briefly.")),
                copyText,
                ask("emoji_alts", T("Ähnliche Emojis", "Similar emojis"), "square.grid.2x2",
                    T("5 Alternativen zu \(t) mit ihrer Nuance.",
                      "5 alternatives to \(t) with their nuance."))])
        case .person:
            return Situation(id: "person", hint: "Personenname", chips: [
                ask("person_who", T("Wer ist das?", "Who is this?"), "person.text.rectangle",
                    T("Wer ist \(t)? Nur berufliche Einordnung: Rolle, Firma, wofür bekannt. Keine Privatinfos.",
                      "Who is \(t)? Professional context only: role, company, what they're known for. No private info.")),
                searchTools,
                ask("person_mails", T("Letzte Mails", "Recent emails"), "tray.full",
                    T("Suche in meinem Gmail nach Mails von/an \(t): die letzten 5 Threads mit je 1 Zeile.",
                      "Search my Gmail for emails from/to \(t): the last 5 threads with 1 line each."))])
        case .org:
            return Situation(id: "org", hint: "Firmenname", chips: [
                ask("org_check", T("Firma checken", "Check company"), "building.2",
                    T("Steckbrief \(t): Geschäftsmodell, Größe, 2 aktuelle News mit Quelle. Max. 8 Zeilen.",
                      "Profile of \(t): business model, size, 2 recent news items with sources. Max. 8 lines.")),
                searchTools,
                ask("org_reviews", Edition.reviewsChip, "star",
                    T("Gibt es \(t) bzw. deren Software auf \(Edition.reviews)? Bewertung, Alternativen und Link.",
                      "Is \(t) or its software listed on \(Edition.reviews)? Rating, alternatives and link."))])
        case .iban, .card: return nil
        }
    }

    // Link mit kurzem Text (Teaser, Navigation)
    static func link(_ s: ContextSignals) -> Situation? {
        guard s.role == "AXLink" || !s.link.isEmpty, !s.isLong else { return nil }
        let target = s.link.isEmpty ? T("das Linkziel", "the link target") : s.link
        let pricing = s.has("preis", "pricing", "tarif", "plans", "kosten", "price")
        return Situation(id: "link", hint: "Link: \(target)", chips: [
            pricing ? ask("link_prices", T("Preise auslesen", "Get pricing"), "eurosign",
                          T("Ruf \(target) ab und bau mir eine kurze Tarif-Tabelle (Plan, Preis, Wichtigstes).",
                            "Fetch \(target) and build me a short pricing table (plan, price, key points)."))
                    : ask("link_preview", T("Vorab lesen", "Preview"), "doc.text.magnifyingglass",
                          T("Ruf \(target) ab und gib mir die 3 Kernaussagen, damit ich nicht klicken muss.",
                            "Fetch \(target) and give me the 3 key points so I don't have to click.")),
            nat("n_later_link", T("Für später", "Save for later"), "bookmark", "later:" + T("Leseliste", "Reading list")),
            nat("n_copy_link", T("Link kopieren", "Copy link"), "link", "copy_link")])
    }

    // 6. Kurzer Begriff (1–3 Wörter, kein Satz)
    static func shortText(_ s: ContextSignals) -> Situation? {
        let t = s.subject
        guard !s.isEditable, !t.isEmpty, t.count <= 40, s.words <= 3, !t.contains("?"), s.link.isEmpty, !t.contains(where: \.isNumber) else { return nil }
        if s.role == "AXLink" { return nil }
        // „Fremd“ = nicht in der Oberflächensprache (Englisch zählt für deutsche Nutzer, Deutsch für englische).
        let foreign = (L10n.isGerman ? s.looksEnglish : s.looksGerman) || t.range(of: #"\p{Han}|\p{Hiragana}|\p{Katakana}|\p{Cyrillic}|\p{Arabic}"#, options: .regularExpression) != nil
        return Situation(id: "term", hint: "Kurzer Begriff", chips: [
            ask("term_explain", T("Begriff erklären", "Explain term"), "lightbulb",
                T("Erklär „\(t)“ kurz: Definition, wofür man es braucht, ein Beispiel. Bezieh dich auf den Zusammenhang auf der Seite.",
                  "Briefly explain “\(t)”: definition, what it's used for, an example. Refer to the context on the page.")),
            foreign ? ask("term_translate", T("Übersetzen", "Translate"), "globe",
                          T("Übersetze „\(t)“ ins Deutsche, mit Bedeutung im Kontext.",
                            "Translate “\(t)” into English, with its meaning in context."))
                    : ask("term_example", T("Beispiel zeigen", "Show example"), "text.magnifyingglass",
                          T("Zeig mir ein konkretes Beispiel für „\(t)“ aus der Praxis (gern Marketing).",
                            "Show me a concrete real-world example of “\(t)” (marketing, ideally).")),
            searchTools])
    }
}
