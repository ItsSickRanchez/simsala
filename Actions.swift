// Simsala – kontextabhängige Schnellaktionen
//
// Zwei Stufen:
//  1. Sofort: Regel-Katalog (unten) bewertet jede Aktion gegen den Kontext (App, Website, Element-Art,
//     Text-Signale) und zeigt die 3 besten.
//  2. Nach 2–3 s: Claude Haiku sieht den Kontext + die besten Kandidaten + deine installierten Skills
//     und wählt/formuliert die 3 klügsten Aktionen. Klappt das nicht, bleiben die Regel-Vorschläge.
//
// Neue Aktionen: einfach unten in `Catalog.all` ergänzen. Skills erscheinen nur, wenn sie installiert
// sind (~/.claude/skills/<name>/SKILL.md) – Kollegen ohne den Skill sehen ihn also nicht.

import AppKit

struct CatalogEntry {
    let action: QuickAction
    let score: (ContextSignals) -> Double   // 0 = passt nicht
}

enum Catalog {
    static func a(_ id: String, _ title: String, _ icon: String, _ prompt: String,
                  _ score: @escaping (ContextSignals) -> Double) -> CatalogEntry {
        CatalogEntry(action: QuickAction(id: id, title: title, icon: icon, prompt: prompt), score: score)
    }
    static func skill(_ name: String, _ title: String, _ prompt: String,
                      _ score: @escaping (ContextSignals) -> Double) -> CatalogEntry {
        CatalogEntry(action: QuickAction(id: "skill:" + name, title: title, icon: "wand.and.stars",
                                         prompt: prompt, kind: .skill(name)), score: score)
    }

    // MARK: Der Katalog
    static let all: [CatalogEntry] = [
        // — Fertige Ergebnisse: Termin / Aufgabe direkt anlegen
        CatalogEntry(action: QuickAction(id: "make_event", title: "Termin eintragen", icon: "calendar.badge.plus",
                                         prompt: "", kind: .event)) { s in
            // Nur wenn wirklich ein Treffen gemeint ist – ein Datum allein (Abschied am 28.12., Deadline) reicht nicht.
            s.mentionsDate && s.has("meeting", "termin", "call", "treffen", "einladung", "invite", "webinar", "workshop", "zoom", "meet.google", "teams-link", "lass uns", "let's meet",
                                   "konzert", "concert", "festival", "party", "feier", "ball", "geburtstag", "hochzeit", "kino", "show",
                                   "auftritt", "gig", "tickets", "ticket", "event", "veranstaltung", "konferenz", "messe", "dinner",
                                   "lunch", "mittagessen", "abendessen", "frühstück", "essen gehen", "drinks", "afterwork", "spiel", "match",
                                   "lesung", "vortrag", "talk", "panel", "meetup", "flug", "zug", "abfahrt", "einlass", "beginn") ? 6 : 0 },
        // Frage an alle („Hat jemand einen North-Data-Account?“) → in deinen Tools nachsehen statt raten.
        a("search_tools", "Tools durchsuchen", "magnifyingglass",
          "Durchsuche mit deinen Connectoren (Slack, Google Drive, Gmail, Notion, Asana, Kalender) alles, was zu dieser Auswahl passt, und sag mir kurz, was du gefunden hast – mit Fundort. Bei einer Frage wie „Hat jemand X?“: Wer hat X schon erwähnt, gibt es Zugangsdaten-Hinweise, Verträge oder Ansprechpartner? Nichts erfinden; wenn nichts da ist, sag das.") { s in
            if s.has("hat jemand", "hat irgendjemand", "weiß jemand", "kennt jemand", "wer hat", "wer kennt", "wer weiß", "gibt es", "wo finde", "wo ist", "anyone", "does anybody", "account", "zugang", "login", "lizenz", "license") { return 6.5 }
            if s.text.contains("?") { return 3.0 }
            return s.text.count > 40 ? 1.6 : 0.6 },
        CatalogEntry(action: QuickAction(id: "make_reminder", title: "Als Aufgabe", icon: "checklist",
                                         prompt: "", kind: .reminder)) { s in
            // Nur bei Bitten in Chat/Mail oder ausdrücklichen To-dos – nicht bei News oder Posts („bis Freitag bewerben“).
            guard !s.isNews, !s.site("instagram.com", "tiktok.com", "linkedin.com", "x.com", "youtube.com") else { return 0 }
            let chat = s.site("slack.com", "mail.google", "outlook", "teams.microsoft", "web.whatsapp") || s.app("slack", "mail", "outlook", "teams", "whatsapp", "messages", "nachrichten", "telegram", "signal")
            let ask = s.has("bitte", "kannst du", "könntest du", "übernimmst du", "deadline", "bis ", "please", "can you")
            if s.has("todo", "to-do", "erinner", "nicht vergessen") || (chat && ask) { return s.mentionsDate ? 4.8 : 3.4 }
            return 0 },
        // — Immer passend (niedrige Grundwerte, damit Spezifisches gewinnt)
        a("explain", "Erklär mir das", "lightbulb", "Erklär mir kurz, was das ist und worum es geht.") { _ in 1.0 },
        // Auffüller ohne Claude – damit es immer 3 sinnvolle Knöpfe gibt
        CatalogEntry(action: Situations.copyText) { s in s.subject.isEmpty ? 0 : 0.3 },
        CatalogEntry(action: Situations.nat("n_shot", "Bildschirmfoto", "camera", "save_image")) { _ in 0.25 },
        a("summary", "Zusammenfassen", "text.alignleft", "Fass das in 3 knappen Punkten zusammen.") { s in s.isLong ? (s.subject.count > 900 ? 3.2 : 2.5) : 0 },
        a("important", "Was ist wichtig?", "exclamationmark.circle", "Was ist hier das Wichtigste für mich – und gibt es etwas, das ich tun muss?") { s in s.isLong ? 1.2 : 0 },

        // — Kommunikation: Slack, Mail, Teams, WhatsApp
        a("reply", "Antwort entwerfen", "arrowshape.turn.up.left", "Entwirf eine kurze, passende Antwort darauf in meinem Ton (direkt, freundlich, auf Augenhöhe).") { s in
            (s.site("slack.com", "mail.google", "outlook", "teams.microsoft", "web.whatsapp", "linkedin.com/messaging") || s.app("slack", "mail", "outlook", "teams", "whatsapp", "telegram", "signal", "messages", "nachrichten")) ? 4 : 0 },
        a("thread_tldr", "Thread zusammenfassen", "bubble.left.and.bubble.right", "Fass den Thread zusammen: Worum geht's, was wurde entschieden, was ist offen, wer muss was tun?") { s in
            (s.site("slack.com") || s.app("slack", "teams")) && s.isLong ? 5.2 : 0 },
        a("todos", "To-dos rausziehen", "checklist", "Zieh alle Aufgaben, Deadlines und Verantwortlichen als kurze Checkliste raus.") { s in
            !s.isNews && !s.site("instagram.com", "tiktok.com", "linkedin.com", "x.com", "youtube.com") && s.subject.count > 120 && s.has("bis ", "deadline", "kannst du", "könntest du", "todo", "to-do", "bitte", "asap", "please", "until", "by friday", "morgen") ? 3 : 0 },
        a("tone", "Ton prüfen", "theatermasks", "Wie kommt diese Nachricht rüber? Gibt es Unterton oder Missverständnis-Potenzial?") { s in
            s.site("slack.com", "mail.google") || s.app("slack", "mail") ? 1.5 : 0 },
        a("mail_reply", "Mail beantworten", "envelope", "Schreib eine kurze, professionelle Antwort-Mail darauf.") { s in
            s.site("mail.google", "outlook") || s.app("mail", "outlook", "spark", "superhuman") ? 4.2 : 0 },

        // — Kalender
        a("cal_prep", "Meeting vorbereiten", "calendar.badge.clock", "Was steht in diesem Termin an? Gib mir 3 Punkte zur Vorbereitung und eine mögliche Agenda.") { s in
            s.site("calendar.google", "outlook.office.com/calendar") || s.app("kalender", "calendar", "fantastical", "notion calendar", "cron") ? 4.5 : 0 },
        a("cal_day", "Tag überblicken", "calendar", "Fass meinen Tag zusammen: Was ist wichtig, wo sind Lücken, wo wird's eng?") { s in
            (s.site("calendar.google") || s.app("kalender", "calendar", "fantastical")) && s.isRegion ? 4 : 0 },

        // — Tabellen & Zahlen
        a("table_insights", "Tabelle analysieren", "tablecells", "Analysiere diese Daten: Was fällt auf (Ausreißer, Trends, Top/Flop)? Kurz und konkret.") { s in
            s.isTable || s.digitShare > 0.15 ? 4.5 : 0 },
        a("formula", "Formel bauen", "function", "Welche Formel brauche ich hier? Schreib sie fertig zum Einfügen und erklär sie in einem Satz.") { s in
            s.site("docs.google.com/spreadsheets") || s.app("numbers", "excel") ? 3.5 : 0 },
        a("chart", "Diagramm-Idee", "chart.bar", "Welche Visualisierung passt zu diesen Zahlen – und welche Kernaussage hätte sie?") { s in s.digitShare > 0.2 ? 2.5 : 0 },
        a("numbers_explain", "Zahlen erklären", "number", "Erklär mir diese Zahlen/KPIs: Was bedeuten sie, sind sie gut oder schlecht?") { s in
            s.digitShare > 0.12 || s.has("%", "kpi", "reach", "reichweite", "impressions", "ctr", "engagement", "umsatz", "revenue") ? 3.2 : 0 },

        // — Social Media
        a("post_why", "Warum läuft's?", "flame", "Analysiere diesen Post: Hook, Format, Emotion – warum performt er (oder nicht)?") { s in
            s.site("instagram.com", "tiktok.com", "linkedin.com", "x.com", "twitter.com", "threads.net", "youtube.com") && s.subject.count > 60 ? 3.8 : 0 },
        a("post_adapt", Edition.adaptTitle, "arrow.triangle.2.circlepath", Edition.adaptPrompt) { s in
            s.site("instagram.com", "tiktok.com", "linkedin.com", "x.com", "twitter.com", "youtube.com", "threads.net") && s.subject.count > 80 ? 3.0 : 0 },
        a("hooks", "Hooks schreiben", "text.quote", "Schreib 5 starke Hooks zu diesem Thema für Social Media.") { s in s.isNews || (s.site("instagram.com", "tiktok.com") && s.subject.count > 60) ? 2.2 : 0 },
        a("comment", "Kommentar schreiben", "text.bubble", "Schreib einen klugen, kurzen Kommentar dazu, der Mehrwert liefert.") { s in
            s.site("linkedin.com", "x.com", "twitter.com", "instagram.com") && s.subject.count > 60 ? 2.6 : 0 },

        // — News & Artikel
        a("news_sowhat", "Was heißt das?", "newspaper", "Was bedeutet diese News für Marketing-Leute in DACH? So-what in 3 Punkten.") { s in s.isNews ? 4 : 0 },
        a("fact_check", "Faktencheck", "checkmark.shield", "Was davon ist belegt, was ist Meinung oder fraglich? Worauf sollte ich achten?") { s in s.isNews || s.has("studie", "study", "laut ", "according") ? 2.4 : 0 },
        a("tldr_article", "Artikel in 3 Sätzen", "doc.plaintext", "TL;DR dieses Artikels in 3 Sätzen, plus das eine Zitat, das man sich merken sollte.") { s in
            !s.host.isEmpty && s.text.count > 1500 ? 3.4 : 0 },

        // — Text bearbeiten (Eingabefelder, Entwürfe)
        a("improve", "Text verbessern", "wand.and.rays", "Verbessere diesen Text: klarer, kürzer, stärker. Gib nur die neue Fassung aus.") { s in s.isEditable && !s.text.isEmpty && !s.looksLikeError && !s.looksLikeCode && !s.app("terminal", "iterm", "warp", "xcode") ? 5 : 0 },
        a("shorter", "Kürzer machen", "scissors", "Mach das halb so lang, ohne Inhalt zu verlieren.") { s in (s.isEditable && s.text.count > 120) || (s.isEditable && s.text.count > 600) ? 2 : 0 },
        a("fix", "Korrigieren", "textformat.abc", "Korrigiere Rechtschreibung und Grammatik. Gib nur den korrigierten Text aus.") { s in s.isEditable && !s.text.isEmpty && !s.looksLikeError && !s.app("terminal", "iterm", "warp", "xcode") ? 4.2 : 0 },
        a("draft", "Text vorschlagen", "pencil.line", "Entwirf passenden Text für dieses leere Feld – anhand dessen, was im Fenster drumherum steht (worauf antworte ich, was wird erwartet?). Gib nur den Text aus.") { s in s.isEditable && s.text.isEmpty ? 6 : 0 },
        a("translate", "Übersetzen", "globe", "Übersetze das ins Deutsche (bzw. ins Englische, falls es schon Deutsch ist).") { s in s.looksEnglish ? 3.6 : (s.isEditable && !s.text.isEmpty ? 0.3 : 0) },

        // — Code, Tech, Fehler
        a("code_explain", "Code erklären", "chevron.left.forwardslash.chevron.right", "Erklär mir diesen Code Schritt für Schritt, einfach verständlich.") { s in
            s.looksLikeCode || s.site("github.com", "gitlab") || s.app("xcode", "code", "cursor", "terminal", "iterm") ? 4.5 : 0 },
        a("error_fix", "Fehler lösen", "ant", "Was bedeutet dieser Fehler und wie behebe ich ihn? Konkrete Schritte.") { s in s.looksLikeError ? 5 : 0 },
        a("pr_review", "PR prüfen", "arrow.triangle.pull", "Review das: Was ist riskant, was fehlt, was würdest du ändern?") { s in s.site("github.com") && s.has("pull", "diff", "commit") ? 4 : 0 },

        // — Projekt-Tools
        a("task_brief", "Briefing schärfen", "doc.text.magnifyingglass", "Ist dieses Briefing/Ticket klar? Was fehlt, was ist unklar? Schreib eine bessere Fassung.") { s in
            s.site("app.asana.com", "notion.so", "linear.app", "atlassian.net", "trello.com", "monday.com", "clickup") || s.app("notion", "asana", "linear") ? 4 : 0 },
        a("next_steps", "Nächste Schritte", "arrow.right.circle", "Was sind die sinnvollen nächsten Schritte hier?") { s in
            s.site("app.asana.com", "notion.so", "linear.app", "atlassian.net") ? 2.8 : 0 },

        // — Bilder, Design, Video
        a("image_describe", "Bild beschreiben", "photo", "Beschreib, was auf dem Bild zu sehen ist und was es aussagt.") { s in s.isImage ? 1.5 : 0 },
        a("design_feedback", "Design-Feedback", "paintbrush", "Gib mir ehrliches Design-Feedback: Hierarchie, Lesbarkeit, was würdest du ändern?") { s in
            s.site("figma.com", "canva.com", "framer.com") || s.app("figma", "canva", "sketch", "photoshop", "illustrator", "keynote", "powerpoint") || s.isImage ? 3.6 : 0 },
        a("alt_text", "Alt-Text", "accessibility", "Schreib einen kurzen Alt-Text für dieses Bild.") { s in s.isImage ? 0.8 : 0 },
        a("video_notes", "Video-Kernaussagen", "play.rectangle", "Worum geht es in diesem Video? Kernaussagen in 3 Punkten.") { s in s.site("youtube.com", "vimeo.com", "loom.com") ? 4 : 0 },

        // — Shopping, Orte, Reisen
        a("compare", "Vergleichen", "scale.3d", "Vergleiche die Optionen hier: Vor- und Nachteile, und was würdest du nehmen?") { s in
            s.site("amazon.", "idealo", "booking.com", "airbnb", "zalando", "otto.de", "check24") ? 4 : 0 },
        a("place", "Ort checken", "mappin.and.ellipse", "Was weißt du über diesen Ort? Lohnt es sich, und was sollte ich wissen?") { s in s.site("maps.google", "google.com/maps", "maps.apple") || s.app("karten", "maps") ? 4 : 0 },

        // — Dokumente & PDFs
        a("doc_questions", "Kritische Fragen", "questionmark.bubble", "Welche 3 kritischen Fragen sollte ich zu diesem Dokument stellen?") { s in
            s.site("docs.google.com/document", "notion.so") || s.app("pages", "word", "preview", "vorschau", "acrobat") ? 3 : 0 },
        a("slides", "In Folien gießen", "rectangle.on.rectangle", "Mach daraus eine Folien-Gliederung (Titel + 3 Bullets pro Folie).") { s in s.isLong && s.subject.count > 1200 ? 1.6 : 0 },

    ] + skillEntries

    // Feste Skill-Vorschläge: hier eigene Skills eintragen (Name, Titel, Prompt, Score).
    // Andere installierte Skills kann Claude trotzdem vorschlagen (siehe SmartActions).
    static let skillEntries: [CatalogEntry] = []

    // MARK: Installierte Skills

    struct SkillInfo { let name: String; let description: String }

    /// Alle Skills aus ~/.claude/skills (Name + Beschreibung aus dem SKILL.md-Kopf).
    static let installedSkills: [SkillInfo] = {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/skills")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.sorted().compactMap { n in
            let f = dir.appendingPathComponent(n).appendingPathComponent("SKILL.md")
            guard let txt = try? String(contentsOf: f, encoding: .utf8) else { return nil }
            var desc = ""
            if let r = txt.range(of: "description:") {
                desc = txt[r.upperBound...].split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
                desc = desc.trimmingCharacters(in: CharacterSet(charactersIn: " \"'>|"))
            }
            return SkillInfo(name: n, description: String(desc.prefix(160)))
        }
    }()
    static let installedNames = Set(installedSkills.map(\.name))

    /// Sofort-Vorschläge: Katalog bewerten, Skills nur wenn installiert, max. 1 Skill unter den Top 3
    /// (außer er passt deutlich besser).
    static func rank(_ s: ContextSignals, limit: Int = 3) -> [QuickAction] {
        if let sit = Situations.detect(s) { return Array((sit.chips + sit.alts).prefix(limit)) }
        let scored = all.compactMap { e -> (QuickAction, Double)? in
            if case .skill(let n) = e.action.kind, !installedNames.contains(n) { return nil }
            let v = e.score(s)
            return v > 0 ? (e.action, v) : nil
        }.sorted { $0.1 > $1.1 }
        var out: [QuickAction] = []
        var skills = 0
        for (act, _) in scored where out.count < limit {
            if act.isSkill { if skills >= 1 { continue }; skills += 1 }
            out.append(act)
        }
        return out
    }

    /// Kandidaten für die schlaue Auswahl (mehr als 3, damit Claude wählen kann).
    static func candidates(_ s: ContextSignals) -> [QuickAction] { rank(s, limit: 12) }
}

// MARK: - Schlaue Auswahl mit Claude Haiku

enum SmartActions {
    /// Fragt Claude Haiku nach den 3 besten Aktionen. Gibt nil zurück, wenn es zu lange dauert oder scheitert.
    static func pick(ctx: CaptureContext, signals: ContextSignals) async -> [QuickAction]? {
        let sit = Situations.detect(signals)
        // Erkannte Situation (Logo, Rezept, Adresse …): die Regeln sind im Test besser als Haiku – nur bei unklaren Bildern nachfragen.
        if let sit, sit.id != "photo" { return nil }
        let cands = (sit.map { $0.chips + $0.alts } ?? Catalog.candidates(signals).filter { !["n_copy", "n_shot"].contains($0.id) })
            + CustomActions.all.map(CustomActions.quick)
        let catalogList = cands.map { a -> String in
            if case .native = a.kind { return "- \(a.id): \(a.title)  [1 Klick, ohne Claude]" }
            return "- \(a.id): \(a.title)"
        }.joined(separator: "\n")
        let fitting = Set(Catalog.all.filter { e in
            if case .skill(let n) = e.action.kind { return Catalog.installedNames.contains(n) && e.score(signals) > 0 }
            return false }.map(\.action.id))
        let skillList = sit != nil ? "(hier keine)" : Catalog.installedSkills.prefix(60).map { k in
            fitting.contains("skill:" + k.name) ? "- skill:\(k.name): \(k.description.prefix(90))" : "- skill:\(k.name)"
        }.joined(separator: "\n")
        let prompt = """
        Ein Nutzer zeigt auf seinem Mac auf etwas und bekommt 3 Schnellaktionen als Knöpfe. Denk wie ein Mensch, \
        der genau das gerade sieht: 1) WAS ist das (ein Logo? ein Urlaubsfoto? ein Rezept? eine Bitte im Chat? ein Begriff?) \
        2) Was würde ich damit als Nächstes TUN wollen? Biete die 3 naheliegendsten, wirklich nützlichen nächsten Schritte an.

        Regeln:
        - Gegenstand ist die AUSWAHL, nicht die Webseite drumherum. Ein Logo oder Foto auf einer News-Seite ist kein Artikel.
        - „Zusammenfassen“, „Was heißt das?“, „Kernaussagen“ nur bei langem Text (mehrere Sätze). Nie bei Bildern, Logos, Namen, kurzen Texten.
        - Arbeits-Aktionen (Slider, Content adaptieren, News-Einordnung) nur bei echten News oder Marken-/Social-Posts – nie bei privaten Dingen wie Urlaubsfotos, Essen, Rezepten, Shopping.
        - Wenn die Antwort schon sichtbar ist (Ort steht da, Firmenname steht da), biete den Schritt DANACH an (merken, planen, vergleichen).
        - Bei langen Threads/Artikeln gehört das Verdichten (Thread zusammenfassen, Zusammenfassen, Was heißt das?) auf Platz 1. \
        Bei einer Bitte an mich zuerst das Festhalten (Als Aufgabe) und Antworten.
        - Termine nur bei echten Verabredungen, nicht wegen eines bloßen Datums. Bei „Hat jemand …?“ zuerst in den Tools suchen (search_tools).
        - Chip-Titel: Deutsch, max. 16 Zeichen, konkret („Flüge suchen“ statt „Mehr Infos“).
        Nimm bevorzugt Aktionen aus der Liste (id angeben). Nur wenn etwas klar Besseres fehlt: id "custom" mit "prompt" (1 Satz an Claude).
        \(sit.map { "\nErkannt: \($0.hint). Die Liste ist schon passend vorsortiert – ändere nur, wenn der Kontext klar etwas anderes nahelegt.\n" } ?? "")
        KONTEXT:
        \(ctx.contextBlock.prefix(1400))

        AKTIONEN:
        \(catalogList)

        INSTALLIERTE SKILLS (höchstens 1, nur wenn er wirklich passt):
        \(skillList.isEmpty ? "(keine)" : skillList)

        Antworte NUR mit JSON, ohne Erklärung:
        [{"id":"…","title":"…"}, …]   (nur bei id "custom" zusätzlich "prompt")
        """
        guard let raw = await QuickComplete.run(prompt, timeout: 4.5),
              let start = raw.firstIndex(of: "["), let end = raw.lastIndex(of: "]"),
              let arr = (try? JSONSerialization.jsonObject(with: Data(raw[start...end].utf8))) as? [[String: Any]]
        else { return nil }

        var out: [QuickAction] = []
        for item in arr.prefix(3) {
            let id = item["id"] as? String ?? "custom"
            var title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            if title.count > 18 { title = String(title.prefix(17)) + "…" }
            let prompt = item["prompt"] as? String ?? ""
            if id.hasPrefix("skill:") {
                let name = String(id.dropFirst(6))
                guard Catalog.installedNames.contains(name) else { continue }
                let known = Catalog.all.first { $0.action.id == id }?.action
                out.append(QuickAction(id: id, title: title.isEmpty ? (known?.title ?? name) : title, icon: "wand.and.stars",
                                       prompt: prompt.isEmpty ? (known?.prompt ?? "Nutze diesen Skill mit der Auswahl.") : prompt,
                                       kind: .skill(name)))
            } else if let known = cands.first(where: { $0.id == id }) ?? Catalog.all.first(where: { $0.action.id == id })?.action {
                out.append(QuickAction(id: id, title: title.isEmpty ? known.title : title, icon: known.icon,
                                       prompt: prompt.isEmpty ? known.prompt : prompt, kind: known.kind))
            } else if !title.isEmpty, !prompt.isEmpty {
                out.append(QuickAction(id: "custom-\(out.count)", title: title, icon: "sparkles", prompt: prompt))
            }
        }
        return out.count == 3 ? out : nil
    }
}

/// Kurze Einmal-Anfrage an ein schnelles Modell: API (falls Key) sonst lokales Claude Code.
enum QuickComplete {
    static let model = "claude-sonnet-5-5"   // im Test besser und schneller als Haiku (1–2 s)

    static func run(_ prompt: String, timeout: TimeInterval) async -> String? {
        await withTaskGroup(of: String?.self) { g in
            g.addTask { Settings.apiKey != nil ? await viaAPI(prompt) : await viaCLI(prompt) }
            g.addTask { try? await Task.sleep(nanoseconds: UInt64(timeout * 1e9)); return nil }
            let first = await g.next() ?? nil
            g.cancelAll()
            return first
        }
    }

    private static func viaAPI(_ prompt: String) async -> String? {
        guard let key = Settings.apiKey else { return nil }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = ["model": model, "max_tokens": 1024, "output_config": ["effort": "low"],
                                   "messages": [["role": "user", "content": prompt]]]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["stop_reason"] as? String != "refusal",
              let content = obj["content"] as? [[String: Any]] else { return nil }
        return content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
    }

    // MARK: Vorgewärmter Claude-Code-Prozess (startet schon beim Shortcut, spart ~1 s)
    private static var warm: (p: Process, inW: FileHandle, out: FileHandle, born: Date)?

    static func prewarm() {
        guard Settings.apiKey == nil, let path = ClaudeCLI.path else { return }
        if let w = warm, w.p.isRunning, Date().timeIntervalSince(w.born) < 120 { return }
        warm?.p.terminate(); warm = nil
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                       "--tools", "", "--strict-mcp-config", "--setting-sources", "",
                       "--no-session-persistence", "--model", model, "--effort", "low",
                       "--system-prompt", "Du antwortest ausschließlich mit dem verlangten JSON."]
        p.currentDirectoryURL = URL(fileURLWithPath: NSTemporaryDirectory())
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        for k in env.keys where k.hasPrefix("CLAUDE_CODE") || k == "CLAUDECODE" { env[k] = nil }
        p.environment = env
        let inP = Pipe(), outP = Pipe()
        p.standardInput = inP; p.standardOutput = outP; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        warm = (p, inP.fileHandleForWriting, outP.fileHandleForReading, Date())
    }

    private static func viaWarm(_ prompt: String) async -> String? {
        if warm == nil || !(warm!.p.isRunning) { prewarm() }
        guard let w = warm else { return nil }
        warm = nil   // jeder Prozess wird nur einmal benutzt
        let msg: [String: Any] = ["type": "user", "message": ["role": "user", "content": prompt]]
        guard var line = try? JSONSerialization.data(withJSONObject: msg) else { return nil }
        line.append(0x0A)
        w.inW.write(line)
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                var buf = Data()
                var result: String?
                while result == nil {
                    let chunk = w.out.availableData
                    if chunk.isEmpty { break }
                    buf.append(chunk)
                    while let nl = buf.firstIndex(of: 0x0A) {
                        let l = buf[buf.startIndex..<nl]; buf.removeSubrange(buf.startIndex...nl)
                        if let o = try? JSONSerialization.jsonObject(with: l) as? [String: Any], o["type"] as? String == "result" {
                            result = o["result"] as? String ?? ""
                        }
                    }
                }
                w.p.terminate()
                cont.resume(returning: result)
            }
        }
    }

    private static func viaCLI(_ prompt: String) async -> String? {
        if let r = await viaWarm(prompt) { return r }
        guard let path = ClaudeCLI.path else { return nil }
        return await withCheckedContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = ["-p", "--output-format", "text", "--tools", "", "--strict-mcp-config", "--setting-sources", "",
                           "--no-session-persistence", "--model", model, "--effort", "low",
                           "--system-prompt", "Du antwortest ausschließlich mit dem verlangten JSON."]
            p.currentDirectoryURL = URL(fileURLWithPath: NSTemporaryDirectory())
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
            p.environment = env
            let inP = Pipe(), outP = Pipe()
            p.standardInput = inP; p.standardOutput = outP; p.standardError = FileHandle.nullDevice
            p.terminationHandler = { _ in
                let d = outP.fileHandleForReading.readDataToEndOfFile()
                cont.resume(returning: String(data: d, encoding: .utf8))
            }
            do {
                try p.run()
                inP.fileHandleForWriting.write(Data(prompt.utf8))
                try? inP.fileHandleForWriting.close()
            } catch { cont.resume(returning: nil) }
        }
    }
}

