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
        CatalogEntry(action: QuickAction(id: "make_event", title: T("Termin eintragen", "Add to calendar"), icon: "calendar.badge.plus",
                                         prompt: "", kind: .event)) { s in
            // Nur wenn wirklich ein Treffen gemeint ist – ein Datum allein (Abschied am 28.12., Deadline) reicht nicht.
            s.mentionsDate && s.has("meeting", "termin", "call", "treffen", "einladung", "invite", "webinar", "workshop", "zoom", "meet.google", "teams-link", "lass uns", "let's meet",
                                   "konzert", "concert", "festival", "party", "feier", "ball", "geburtstag", "hochzeit", "kino", "show",
                                   "auftritt", "gig", "tickets", "ticket", "event", "veranstaltung", "konferenz", "messe", "dinner",
                                   "lunch", "mittagessen", "abendessen", "frühstück", "essen gehen", "drinks", "afterwork", "spiel", "match",
                                   "lesung", "vortrag", "talk", "panel", "meetup", "flug", "zug", "abfahrt", "einlass", "beginn",
                                   "appointment", "birthday", "wedding", "conference", "flight", "train", "departure", "doors open", "starts at") ? 6 : 0 },
        // Terminwunsch ohne Datum („Wann hast du Zeit?“) → gemeinsame freie Slots im Google Kalender.
        CatalogEntry(action: Situations.findSlot) { s in s.wantsMeeting ? (s.mentionsDate ? 5.5 : 7) : 0 },
        // Frage an alle („Hat jemand einen North-Data-Account?“) → in deinen Tools nachsehen statt raten.
        a("search_tools", T("Tools durchsuchen", "Search my tools"), "magnifyingglass",
          T("Durchsuche mit deinen Connectoren (Slack, Google Drive, Gmail, Notion, Asana, Kalender) alles, was zu dieser Auswahl passt, und sag mir kurz, was du gefunden hast – mit Fundort. Bei einer Frage wie „Hat jemand X?“: Wer hat X schon erwähnt, gibt es Zugangsdaten-Hinweise, Verträge oder Ansprechpartner? Nichts erfinden; wenn nichts da ist, sag das.", "Use your connectors (Slack, Google Drive, Gmail, Notion, Asana, Calendar) to search for everything related to this selection and briefly tell me what you found – with where you found it. For a question like “Does anyone have X?”: who has mentioned X before, are there hints about credentials, contracts or contacts? Don't make anything up; if there's nothing, say so.")) { s in
            if s.has("hat jemand", "hat irgendjemand", "weiß jemand", "kennt jemand", "wer hat", "wer kennt", "wer weiß", "gibt es", "wo finde", "wo ist", "anyone", "does anybody", "does anyone", "who has", "who knows", "where can i find", "account", "zugang", "login", "lizenz", "license") { return 6.5 }
            if s.text.contains("?") { return 3.0 }
            return s.text.count > 40 ? 1.6 : 0.6 },
        CatalogEntry(action: QuickAction(id: "make_reminder", title: T("Als Aufgabe", "Add as task"), icon: "checklist",
                                         prompt: "", kind: .reminder)) { s in
            // Nur bei Bitten in Chat/Mail oder ausdrücklichen To-dos – nicht bei News oder Posts („bis Freitag bewerben“).
            guard !s.isNews, !s.site("instagram.com", "tiktok.com", "linkedin.com", "x.com", "youtube.com") else { return 0 }
            let chat = s.site("slack.com", "mail.google", "outlook", "teams.microsoft", "web.whatsapp") || s.app("slack", "mail", "outlook", "teams", "whatsapp", "messages", "nachrichten", "telegram", "signal")
            let ask = s.has("bitte", "kannst du", "könntest du", "übernimmst du", "deadline", "bis ", "please", "can you", "could you")
            if s.has("todo", "to-do", "erinner", "nicht vergessen", "remind", "don't forget") || (chat && ask) { return s.mentionsDate ? 4.8 : 3.4 }
            return 0 },
        // — Immer passend (niedrige Grundwerte, damit Spezifisches gewinnt)
        a("explain", T("Erklär mir das", "Explain this"), "lightbulb", T("Erklär mir kurz, was das ist und worum es geht.", "Briefly explain what this is and what it's about.")) { _ in 1.0 },
        // Auffüller ohne Claude – damit es immer 3 sinnvolle Knöpfe gibt
        CatalogEntry(action: Situations.copyText) { s in s.subject.isEmpty ? 0 : 0.3 },
        CatalogEntry(action: Situations.nat("n_shot", T("Bildschirmfoto", "Screenshot"), "camera", "save_image")) { _ in 0.25 },
        a("summary", T("Zusammenfassen", "Summarize"), "text.alignleft", T("Fass das in 3 knappen Punkten zusammen.", "Summarize this in 3 concise bullet points.")) { s in s.isLong ? (s.subject.count > 900 ? 3.2 : 2.5) : 0 },
        a("important", T("Was ist wichtig?", "What matters?"), "exclamationmark.circle", T("Was ist hier das Wichtigste für mich – und gibt es etwas, das ich tun muss?", "What's most important here for me – and is there anything I need to do?")) { s in s.isLong ? 1.2 : 0 },

        // — Kommunikation: Slack, Mail, Teams, WhatsApp
        a("reply", T("Antwort entwerfen", "Draft reply"), "arrowshape.turn.up.left", T("Entwirf eine kurze, passende Antwort darauf in meinem Ton (direkt, freundlich, auf Augenhöhe).", "Draft a short, fitting reply to this in my tone (direct, friendly, on equal footing). Write the reply in the language of the original conversation.")) { s in
            (s.site("slack.com", "mail.google", "outlook", "teams.microsoft", "web.whatsapp", "linkedin.com/messaging") || s.app("slack", "mail", "outlook", "teams", "whatsapp", "telegram", "signal", "messages", "nachrichten")) ? 4 : 0 },
        a("thread_tldr", T("Thread zusammenfassen", "Summarize thread"), "bubble.left.and.bubble.right", T("Fass den Thread zusammen: Worum geht's, was wurde entschieden, was ist offen, wer muss was tun?", "Summarize the thread: what's it about, what was decided, what's open, who needs to do what?")) { s in
            (s.site("slack.com") || s.app("slack", "teams")) && s.isLong ? 5.2 : 0 },
        a("todos", T("To-dos rausziehen", "Extract to-dos"), "checklist", T("Zieh alle Aufgaben, Deadlines und Verantwortlichen als kurze Checkliste raus.", "Pull out all tasks, deadlines and owners as a short checklist.")) { s in
            !s.isNews && !s.site("instagram.com", "tiktok.com", "linkedin.com", "x.com", "youtube.com") && s.subject.count > 120 && s.has("bis ", "deadline", "kannst du", "könntest du", "todo", "to-do", "bitte", "asap", "please", "until", "by friday", "morgen") ? 3 : 0 },
        a("tone", T("Ton prüfen", "Check tone"), "theatermasks", T("Wie kommt diese Nachricht rüber? Gibt es Unterton oder Missverständnis-Potenzial?", "How does this message come across? Is there any undertone or potential for misunderstanding?")) { s in
            s.site("slack.com", "mail.google") || s.app("slack", "mail") ? 1.5 : 0 },
        a("mail_reply", T("Mail beantworten", "Reply to email"), "envelope", T("Schreib eine kurze, professionelle Antwort-Mail darauf.", "Write a short, professional reply email to this. Write it in the language of the original email.")) { s in
            s.site("mail.google", "outlook") || s.app("mail", "outlook", "spark", "superhuman") ? 4.2 : 0 },

        // — Kalender
        a("cal_prep", T("Meeting vorbereiten", "Prep meeting"), "calendar.badge.clock", T("Was steht in diesem Termin an? Gib mir 3 Punkte zur Vorbereitung und eine mögliche Agenda.", "What is this meeting about? Give me 3 points to prepare and a possible agenda.")) { s in
            s.site("calendar.google", "outlook.office.com/calendar") || s.app("kalender", "calendar", "fantastical", "notion calendar", "cron") ? 4.5 : 0 },
        a("cal_day", T("Tag überblicken", "Day overview"), "calendar", T("Fass meinen Tag zusammen: Was ist wichtig, wo sind Lücken, wo wird's eng?", "Summarize my day: what's important, where are the gaps, where does it get tight?")) { s in
            (s.site("calendar.google") || s.app("kalender", "calendar", "fantastical")) && s.isRegion ? 4 : 0 },

        // — Tabellen & Zahlen
        a("table_insights", T("Tabelle analysieren", "Analyze table"), "tablecells", T("Analysiere diese Daten: Was fällt auf (Ausreißer, Trends, Top/Flop)? Kurz und konkret.", "Analyze this data: what stands out (outliers, trends, top/flop)? Brief and concrete.")) { s in
            s.isTable || s.digitShare > 0.15 ? 4.5 : 0 },
        a("formula", T("Formel bauen", "Build formula"), "function", T("Welche Formel brauche ich hier? Schreib sie fertig zum Einfügen und erklär sie in einem Satz.", "Which formula do I need here? Write it ready to paste and explain it in one sentence.")) { s in
            s.site("docs.google.com/spreadsheets") || s.app("numbers", "excel") ? 3.5 : 0 },
        a("chart", T("Diagramm-Idee", "Chart idea"), "chart.bar", T("Welche Visualisierung passt zu diesen Zahlen – und welche Kernaussage hätte sie?", "Which visualization fits these numbers – and what would its key message be?")) { s in s.digitShare > 0.2 ? 2.5 : 0 },
        a("numbers_explain", T("Zahlen erklären", "Explain numbers"), "number", T("Erklär mir diese Zahlen/KPIs: Was bedeuten sie, sind sie gut oder schlecht?", "Explain these numbers/KPIs to me: what do they mean, are they good or bad?")) { s in
            s.digitShare > 0.12 || s.has("%", "kpi", "reach", "reichweite", "impressions", "ctr", "engagement", "umsatz", "revenue") ? 3.2 : 0 },

        // — Social Media
        a("post_why", T("Warum läuft's?", "Why it works?"), "flame", T("Analysiere diesen Post: Hook, Format, Emotion – warum performt er (oder nicht)?", "Analyze this post: hook, format, emotion – why does it perform (or not)?")) { s in
            s.site("instagram.com", "tiktok.com", "linkedin.com", "x.com", "twitter.com", "threads.net", "youtube.com") && s.subject.count > 60 ? 3.8 : 0 },
        a("post_adapt", Edition.adaptTitle, "arrow.triangle.2.circlepath", Edition.adaptPrompt) { s in
            s.site("instagram.com", "tiktok.com", "linkedin.com", "x.com", "twitter.com", "youtube.com", "threads.net") && s.subject.count > 80 ? 3.0 : 0 },
        a("hooks", T("Hooks schreiben", "Write hooks"), "text.quote", T("Schreib 5 starke Hooks zu diesem Thema für Social Media.", "Write 5 strong social media hooks on this topic.")) { s in s.isNews || (s.site("instagram.com", "tiktok.com") && s.subject.count > 60) ? 2.2 : 0 },
        a("comment", T("Kommentar schreiben", "Write comment"), "text.bubble", T("Schreib einen klugen, kurzen Kommentar dazu, der Mehrwert liefert.", "Write a smart, short comment on this that adds value. Write it in the language of the post.")) { s in
            s.site("linkedin.com", "x.com", "twitter.com", "instagram.com") && s.subject.count > 60 ? 2.6 : 0 },

        // — News & Artikel
        a("news_sowhat", T("Was heißt das?", "What it means"), "newspaper", T("Was bedeutet diese News für Marketing-Leute in DACH? So-what in 3 Punkten.", "What does this news mean for marketers? The so-what in 3 points.")) { s in s.isNews ? 4 : 0 },
        a("fact_check", T("Faktencheck", "Fact check"), "checkmark.shield", T("Was davon ist belegt, was ist Meinung oder fraglich? Worauf sollte ich achten?", "What of this is backed by evidence, what is opinion or questionable? What should I watch out for?")) { s in s.isNews || s.has("studie", "study", "laut ", "according") ? 2.4 : 0 },
        a("tldr_article", T("Artikel in 3 Sätzen", "Article in 3 lines"), "doc.plaintext", T("TL;DR dieses Artikels in 3 Sätzen, plus das eine Zitat, das man sich merken sollte.", "TL;DR of this article in 3 sentences, plus the one quote worth remembering.")) { s in
            !s.host.isEmpty && s.text.count > 1500 ? 3.4 : 0 },

        // — Text bearbeiten (Eingabefelder, Entwürfe)
        a("improve", T("Text verbessern", "Improve text"), "wand.and.rays", T("Verbessere diesen Text: klarer, kürzer, stärker. Gib nur die neue Fassung aus.", "Improve this text: clearer, shorter, stronger. Keep its language. Output only the new version.")) { s in s.isEditable && !s.text.isEmpty && !s.looksLikeError && !s.looksLikeCode && !s.app("terminal", "iterm", "warp", "xcode") ? 5 : 0 },
        a("shorter", T("Kürzer machen", "Make shorter"), "scissors", T("Mach das halb so lang, ohne Inhalt zu verlieren.", "Make this half as long without losing content. Keep its language.")) { s in (s.isEditable && s.text.count > 120) || (s.isEditable && s.text.count > 600) ? 2 : 0 },
        a("fix", T("Korrigieren", "Fix spelling"), "textformat.abc", T("Korrigiere Rechtschreibung und Grammatik. Gib nur den korrigierten Text aus.", "Fix spelling and grammar. Keep its language. Output only the corrected text.")) { s in s.isEditable && !s.text.isEmpty && !s.looksLikeError && !s.app("terminal", "iterm", "warp", "xcode") ? 4.2 : 0 },
        a("draft", T("Text vorschlagen", "Suggest text"), "pencil.line", T("Entwirf passenden Text für dieses leere Feld – anhand dessen, was im Fenster drumherum steht (worauf antworte ich, was wird erwartet?). Gib nur den Text aus.", "Draft fitting text for this empty field – based on what's around it in the window (what am I replying to, what's expected?). Use the language of the surrounding conversation. Output only the text.")) { s in s.isEditable && s.text.isEmpty ? 6 : 0 },
        a("translate", T("Übersetzen", "Translate"), "globe", T("Übersetze das ins Deutsche (bzw. ins Englische, falls es schon Deutsch ist).", "Translate this into English (or into German if it is already English).")) { s in (L10n.isGerman ? s.looksEnglish : s.looksGerman) ? 3.6 : (s.isEditable && !s.text.isEmpty ? 0.3 : 0) },

        // — Code, Tech, Fehler
        a("code_explain", T("Code erklären", "Explain code"), "chevron.left.forwardslash.chevron.right", T("Erklär mir diesen Code Schritt für Schritt, einfach verständlich.", "Explain this code to me step by step, in simple terms.")) { s in
            s.looksLikeCode || s.site("github.com", "gitlab") || s.app("xcode", "code", "cursor", "terminal", "iterm") ? 4.5 : 0 },
        a("error_fix", T("Fehler lösen", "Fix error"), "ant", T("Was bedeutet dieser Fehler und wie behebe ich ihn? Konkrete Schritte.", "What does this error mean and how do I fix it? Concrete steps.")) { s in s.looksLikeError ? 5 : 0 },
        a("pr_review", T("PR prüfen", "Review PR"), "arrow.triangle.pull", T("Review das: Was ist riskant, was fehlt, was würdest du ändern?", "Review this: what's risky, what's missing, what would you change?")) { s in s.site("github.com") && s.has("pull", "diff", "commit") ? 4 : 0 },

        // — Projekt-Tools
        a("task_brief", T("Briefing schärfen", "Sharpen brief"), "doc.text.magnifyingglass", T("Ist dieses Briefing/Ticket klar? Was fehlt, was ist unklar? Schreib eine bessere Fassung.", "Is this brief/ticket clear? What's missing, what's unclear? Write a better version.")) { s in
            s.site("app.asana.com", "notion.so", "linear.app", "atlassian.net", "trello.com", "monday.com", "clickup") || s.app("notion", "asana", "linear") ? 4 : 0 },
        a("next_steps", T("Nächste Schritte", "Next steps"), "arrow.right.circle", T("Was sind die sinnvollen nächsten Schritte hier?", "What are the sensible next steps here?")) { s in
            s.site("app.asana.com", "notion.so", "linear.app", "atlassian.net") ? 2.8 : 0 },

        // — Bilder, Design, Video
        a("image_describe", T("Bild beschreiben", "Describe image"), "photo", T("Beschreib, was auf dem Bild zu sehen ist und was es aussagt.", "Describe what can be seen in the image and what it conveys.")) { s in s.isImage ? 1.5 : 0 },
        a("design_feedback", T("Design-Feedback", "Design feedback"), "paintbrush", T("Gib mir ehrliches Design-Feedback: Hierarchie, Lesbarkeit, was würdest du ändern?", "Give me honest design feedback: hierarchy, readability, what would you change?")) { s in
            s.site("figma.com", "canva.com", "framer.com") || s.app("figma", "canva", "sketch", "photoshop", "illustrator", "keynote", "powerpoint") || s.isImage ? 3.6 : 0 },
        a("alt_text", T("Alt-Text", "Alt text"), "accessibility", T("Schreib einen kurzen Alt-Text für dieses Bild.", "Write a short alt text for this image.")) { s in s.isImage ? 0.8 : 0 },
        a("video_notes", T("Video-Kernaussagen", "Video key points"), "play.rectangle", T("Worum geht es in diesem Video? Kernaussagen in 3 Punkten.", "What is this video about? Key points in 3 bullets.")) { s in s.site("youtube.com", "vimeo.com", "loom.com") ? 4 : 0 },

        // — Shopping, Orte, Reisen
        a("compare", T("Vergleichen", "Compare"), "scale.3d", T("Vergleiche die Optionen hier: Vor- und Nachteile, und was würdest du nehmen?", "Compare the options here: pros and cons, and which would you pick?")) { s in
            s.site("amazon.", "idealo", "booking.com", "airbnb", "zalando", "otto.de", "check24") ? 4 : 0 },
        a("place", T("Ort checken", "Check place"), "mappin.and.ellipse", T("Was weißt du über diesen Ort? Lohnt es sich, und was sollte ich wissen?", "What do you know about this place? Is it worth it, and what should I know?")) { s in s.site("maps.google", "google.com/maps", "maps.apple") || s.app("karten", "maps") ? 4 : 0 },

        // — Dokumente & PDFs
        a("doc_questions", T("Kritische Fragen", "Critical questions"), "questionmark.bubble", T("Welche 3 kritischen Fragen sollte ich zu diesem Dokument stellen?", "What 3 critical questions should I ask about this document?")) { s in
            s.site("docs.google.com/document", "notion.so") || s.app("pages", "word", "preview", "vorschau", "acrobat") ? 3 : 0 },
        a("slides", T("In Folien gießen", "Turn into slides"), "rectangle.on.rectangle", T("Mach daraus eine Folien-Gliederung (Titel + 3 Bullets pro Folie).", "Turn this into a slide outline (title + 3 bullets per slide).")) { s in s.isLong && s.subject.count > 1200 ? 1.6 : 0 },

    ] + skillEntries

    // Feste Skill-Vorschläge stehen in Skills.swift (eigene Ausgabe: per OVERLAY ersetzen).
    static var skillEntries: [CatalogEntry] { SkillCatalog.entries }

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
    /// Skills, die bei dieser Auswahl fest dazugehören (installiert, Score ≥ 4.5), bester zuerst.
    static func mustSkills(_ s: ContextSignals, max: Int = 1, min: Double = 8) -> [QuickAction] {
        Array(skillEntries.compactMap { e -> (QuickAction, Double)? in
            guard case .skill(let n) = e.action.kind, installedNames.contains(n) else { return nil }
            let v = e.score(s); return v >= min ? (e.action, v) : nil
        }.sorted { $0.1 > $1.1 }.prefix(max).map(\.0))
    }
    /// Pflicht-Skill nach vorn holen, falls er in den Vorschlägen fehlt (z. B. Slider-Builder bei News).
    static func withMustSkill(_ acts: [QuickAction], _ s: ContextSignals, limit: Int = 3) -> [QuickAction] {
        guard Situations.detect(s)?.sensitive != true, let m = mustSkills(s).first else { return acts }
        // Pflicht-Skill steht immer vorn (z. B. bei News der Slider-Builder), auch nach dem Personalisieren.
        return Array(([m] + acts.filter { $0.id != m.id }).prefix(limit))
    }

    static func rank(_ s: ContextSignals, limit: Int = 3) -> [QuickAction] {
        if let sit = Situations.detect(s) {
            let l = Array((sit.chips + sit.alts).prefix(limit))
            return sit.sensitive ? l : withMustSkill(l, s, limit: limit)
        }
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
            // „Termin finden“ immer anbieten: Ob jemand ein Treffen will, entscheidet Claude nach dem Sinn – auch bei Tippfehlern
            // und Umschreibungen, die keine Regel kennt („Bock auf nen Kaffee?“, „können wri man trmin machen“).
            + (sit == nil ? [Situations.findSlot] : [])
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
        - Termine nur bei echten Verabredungen, nicht wegen eines bloßen Datums. Will jemand einen Termin ohne festes Datum \
        („Wann hast du Zeit?“, „Wollen wir mal über X sprechen?“), ist find_slot (Termin finden) Platz 1. Entscheide nach dem SINN, \
        nicht nach Stichwörtern: Tippfehler („trmin“, „wri“), Umschreibungen („Bock auf nen Kaffee?“, „magst du mal draufschauen, \
        gern zusammen?“, „ob wir die Session machen könnten“) und jede Sprache zählen. Kein Termin: bloße Absagen, erledigte Treffen, \
        Aufgaben ohne Gespräch. Bei „Hat jemand …?“ zuerst in den Tools suchen (search_tools).
        - Chip-Titel: auf \(L10n.answerLanguage), max. 16 Zeichen, konkret (\(T("„Flüge suchen“ statt „Mehr Infos“", "“Find flights” instead of “More info”"))). Auch bei "custom" den "prompt" auf \(L10n.answerLanguage).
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
                                       prompt: prompt.isEmpty ? (known?.prompt ?? T("Nutze diesen Skill mit der Auswahl.", "Use this skill with the selection.")) : prompt,
                                       kind: .skill(name)))
            } else if let known = cands.first(where: { $0.id == id }) ?? Catalog.all.first(where: { $0.action.id == id })?.action {
                out.append(QuickAction(id: id, title: title.isEmpty ? known.title : title, icon: known.icon,
                                       prompt: prompt.isEmpty ? known.prompt : prompt, kind: known.kind))
            } else if !title.isEmpty, !prompt.isEmpty {
                out.append(QuickAction(id: "custom-\(out.count)", title: title, icon: "sparkles", prompt: prompt))
            }
        }
        return out.count == 3 ? Catalog.withMustSkill(out, signals) : nil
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

