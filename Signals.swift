// Simsala – was Simsala über die Auswahl weiß (ohne App-Abhängigkeiten, damit es sich einzeln testen lässt)

import Foundation
import CoreGraphics
import NaturalLanguage

/// Sprache der Oberfläche: folgt der Systemsprache (Deutsch → Deutsch, sonst Englisch).
/// Überschreibbar in den Einstellungen (UserDefaults-Schlüssel "appLanguage": "system" | "de" | "en").
enum L10n {
    static let isGerman: Bool = {
        let o = UserDefaults.standard.string(forKey: "appLanguage") ?? "system"
        if o == "de" { return true }
        if o == "en" { return false }
        return (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("de")
    }()
    /// Hinweis für Claude, in welcher Sprache geantwortet werden soll.
    static var answerLanguage: String { isGerman ? "Deutsch" : "English" }
}

/// Liefert den deutschen oder englischen Text, je nach Oberflächensprache.
@inline(__always) func T(_ de: String, _ en: String) -> String { L10n.isGerman ? de : en }

// Ausgabe-Texte (Edition) stehen in Edition.swift.

struct QuickAction: Identifiable, Equatable {
    enum Kind: Equatable { case ask, skill(String), event, reminder, slots, native(String) }
    let id: String
    var title: String          // Chip-Text, max. ~16 Zeichen
    var icon: String           // SF Symbol
    var prompt: String         // was an Claude geht
    var kind: Kind = .ask

    var isSkill: Bool { if case .skill = kind { return true }; return false }
}

/// Alles, wonach Regeln matchen können.
struct ContextSignals {
    let app: String            // App-Name, klein
    let bundle: String         // Bundle-ID, klein
    let host: String           // Website-Host + Pfad, klein (leer wenn keine)
    let url: String
    let role: String           // AX-Rolle des Elements
    let text: String           // ausgelesener Text (Original)
    let lower: String          // ausgelesener Text + Titel, klein
    let isRegion: Bool
    // Neu: Bildverständnis und Größe
    var labels: [String] = []  // Apple-Vision-Szenen (beach, food, document …)
    var ocr: String = ""       // im Bild erkannter Text
    var barcode: String = ""   // Inhalt eines QR-/Barcodes
    var size: CGSize = .zero   // Größe der Auswahl in Punkten
    var screenShare: Double = 0 // Anteil am Bildschirm
    var link: String = ""      // Linkziel, falls die Auswahl ein Link ist
    var title: String = ""     // Fenster-/Seitentitel
    var label: String = ""     // Alt-Text / Beschriftung des Elements

    func site(_ hosts: String...) -> Bool { hosts.contains { host.contains($0) } }
    func app(_ names: String...) -> Bool { names.contains { app.contains($0) || bundle.contains($0) } }
    func has(_ words: String...) -> Bool { words.contains { lower.contains($0) } }
    func count(_ words: [String]) -> Int { words.reduce(0) { $0 + (lower.contains($1) ? 1 : 0) } }
    func seen(_ names: String...) -> Bool { names.contains { n in labels.contains { $0 == n || $0.hasPrefix(n + "_") || $0.hasSuffix("_" + n) } } }

    /// Der eigentliche Text der Auswahl: ausgelesen, sonst aus dem Bild erkannt.
    var subject: String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { t = ocr.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Manche Apps (Slack, Teams, Browser) liefern den Inhalt nur in der Beschriftung des Elements.
        if t.isEmpty, label.count >= 20 { t = label.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Zeitstempel von Chat-Nachrichten („16:45“, „16:45 Uhr“) gehören nicht zum Inhalt.
        // Nur Zeitstempel als Metadaten: am Zeilenende oder durch zwei Leerzeichen abgesetzt (nicht „Meeting um 15:30 im Raum“).
        return t.replacingOccurrences(of: #"(?m)(\s{2,}|^|[.!]\s)\d{1,2}:\d{2}(\s?uhr)?\.?[ \t]*$|\s{2,}\d{1,2}:\d{2}(\s?uhr)?(?=\s{2,}|\n)"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Auf einer Artikelseite: die Auswahl ist die Schlagzeile (steckt im Fenstertitel) oder die ganze Seite.
    var onArticlePage: Bool { pageArticleLink != nil && !isEditable && !isImage }
    var isPageHeadline: Bool {
        let s = subject.lowercased()
        return onArticlePage && (s.isEmpty || (s.count >= 12 && title.lowercased().contains(s)))
    }
    var words: Int { subject.split(whereSeparator: { $0.isWhitespace }).count }
    var sentences: Int { subject.components(separatedBy: CharacterSet(charactersIn: ".!?\n")).filter { $0.trimmingCharacters(in: .whitespaces).count > 12 }.count }
    /// Langer Text: erst ab hier ergeben „Zusammenfassen“ & Co. Sinn.
    var isLong: Bool { subject.count >= 280 && sentences >= 2 }

    var isEditable: Bool { ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField"].contains(role) }
    var isImage: Bool { role == "AXImage" }
    var isControl: Bool { ["AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXMenuBarItem", "AXDockItem", "AXTab"].contains(role) }
    var isTable: Bool { ["AXTable", "AXGrid", "AXRow", "AXCell", "AXOutline"].contains(role) || site("docs.google.com/spreadsheets", "sheets.google") || app("numbers", "excel") }
    var digitShare: Double {
        let d = text.filter(\.isNumber).count
        return text.isEmpty ? 0 : Double(d) / Double(text.count)
    }
    var looksLikeCode: Bool {
        count(["func ", "def ", "const ", "import ", "return ", "=>", "{", "};", "class ", "<div", "select ", "npm ", "git "]) >= 2
    }
    var looksLikeError: Bool { has("error", "err!", "fatal:", "fehler", "exception", "failed", "fehlgeschlagen", "traceback", "undefined", "denied", " 404", "500 ") }
    var looksEnglish: Bool { count([" the ", " and ", " is ", " with ", " for ", " you ", " this "]) >= 3 }
    var looksGerman: Bool { count([" der ", " die ", " und ", " ist ", " nicht ", " mit ", " das ", " ich "]) >= 3 }
    static let newsHosts = ["news.google", "spiegel.de", "zeit.de", "faz.net", "sueddeutsche", "handelsblatt", "t3n.de",
        "heise.de", "golem.de", "techcrunch", "theverge", "wired", "bbc.", "nytimes", "tagesschau", "welt.de",
        "manager-magazin", "businessinsider", "horizont.net", "wuv.de", "meedia", "kress.de", "reuters",
        "bloomberg", "cnbc", "axios", "engadget", "9to5mac", "macrumors", "theinformation", "n-tv.de", "stern.de",
        "focus.de", "bild.de", "netzpolitik", "gruenderszene", "onlinemarketing.de", "absatzwirtschaft", "lead-digital"]
    /// Enthält der Text ein Datum oder eine Uhrzeit?
    var mentionsDate: Bool { Self.mentionsDate(in: lower) }
    static func mentionsDate(in lower: String) -> Bool {
        lower.range(of: #"\b\d{1,2}\.\s?\d{1,2}\.|\b\d{1,2}:\d{2}\b|\b\d{1,2}\.\d{2}\s?uhr\b|\b\d{1,2}\s?uhr\b|\b(montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag|morgen|übermorgen|nächste woche|monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow|next week)\b|\b\d{1,2}\.\s?(januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember)|\b(january|february|march|april|june|july|august|september|october|november|december)\s\d{1,2}\b|\b\d{1,2}\s?pm\b|\b\d{1,2}am\b"#,
                    options: .regularExpression) != nil
    }
    /// Will jemand einen Termin ausmachen – auch ganz ohne Datum („Wann hast du Zeit?“, „Wollen wir mal über X sprechen?“)?
    var wantsMeeting: Bool { ContextSignals.wantsMeeting(in: lower) }
    /// Erst so, wie es dasteht; dann mit korrigierten Tippfehlern („können wri man trmin machen“ → „können wir mal termin machen“).
    static func wantsMeeting(in text: String) -> Bool {
        text.range(of: rxWantsMeeting, options: .regularExpression) != nil
            || fixTypos(text).range(of: rxWantsMeeting, options: .regularExpression) != nil
    }

    // MARK: Tippfehler-Toleranz („Meintest du …?“) für Terminwörter

    /// Wörter, auf die vertippte Wörter korrigiert werden. Nur Termin-Vokabular – der Rest bleibt unangetastet.
    static let meetingVocab: [String] = [
        "termin", "termine", "zeit", "treffen", "sprechen", "besprechen", "telefonieren", "telefonat", "quatschen", "austauschen",
        "austausch", "callen", "call", "meeting", "session", "gespräch", "zusammensetzen", "abstimmen", "abstimmung", "einplanen",
        "ausmachen", "vereinbaren", "nachholen", "durchgehen", "connecten", "workshop", "kaffee", "mittagessen", "lunch",
        "wir", "uns", "mal", "kurz", "können", "könnten", "wollen", "sollen", "sollten", "würden", "machen", "hast", "habt",
        "wann", "passt", "lass", "lasst", "woche", "nächste", "diese", "morgen", "heute", "gerne", "lust", "kapazität",
        "free", "available", "meet", "sync", "catch", "talk", "chat", "schedule"]

    static func fixTypos(_ text: String) -> String {
        var out = "", word = ""
        func flush() { if !word.isEmpty { out += closest(word); word = "" } }
        for ch in text { if ch.isLetter { word.append(ch) } else { flush(); out.append(ch) } }
        flush()
        return out
    }

    /// Nächstes Wort aus dem Vokabular, wenn es nah genug ist (1 Fehler, ab 7 Buchstaben 2). 3-Buchstaben-Wörter nur bei Dreher („wri“ → „wir“).
    private static func closest(_ w: String) -> String {
        guard w.count >= 3, w.count <= 16, !meetingVocab.contains(w) else { return w }
        var best: (String, Int)? = nil
        for v in meetingVocab where abs(v.count - w.count) <= 2 {
            let d = editDistance(w, v)
            let limit = w.count <= 3 ? (Set(w) == Set(v) ? 1 : 0) : (w.count >= 7 ? 2 : 1)
            if d <= limit, best == nil || d < best!.1 { best = (v, d) }
        }
        return best?.0 ?? w
    }

    /// Damerau-Levenshtein (mit Buchstabendrehern).
    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }; if b.isEmpty { return a.count }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }; for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count { for j in 1...b.count {
            let c = a[i-1] == b[j-1] ? 0 : 1
            d[i][j] = min(d[i-1][j] + 1, d[i][j-1] + 1, d[i-1][j-1] + c)
            if i > 1, j > 1, a[i-1] == b[j-2], a[i-2] == b[j-1] { d[i][j] = min(d[i][j], d[i-2][j-2] + 1) }
        } }
        return d[a.count][b.count]
    }
    static let rxWantsMeeting = #"wann (hast|habt|haben) (du|ihr|sie) ([a-zäöü]+ ){0,3}zeit|wann (passt|geht|klappt) (es |das )?(dir|euch|ihnen|bei dir|bei euch)|(hast|habt|hätten?st) (du|ihr|sie) ([a-zäöü]+ ){0,3}(zeit|kapa|kapazität|lust auf)|(wollen|sollen|können|könnten|müssen|müssten) wir (uns )?([^.?!\n]{0,50} )?(sprechen|besprechen|telefonieren|quatschen|treffen|austauschen|connecten|callen|zusammensetzen|durchgehen|abstimmen|syncen)|lass(t)? uns ([^.?!\n]{0,40} )?(sprechen|besprechen|telefonieren|treffen|austauschen|quatschen|zusammensetzen|callen|connecten|abstimmen|syncen)|(kurzer|kurzen|schnellen|schneller) (call|austausch|sync|termin|abstimmung|check-?in)|termin (finden|machen|vereinbaren|ausmachen|abstimmen|einstellen)|(kaffee|coffee|lunch|mittagessen) (trinken|gehen|chat|zusammen)|when (are|is|would) (you|it) ([a-z]+ )?(free|available|work)|(do|would) you have (some |a bit of |time)|let'?s (catch up|talk|chat|meet|sync|hop on|jump on|find a time)|(can|could|shall|should) we ([^.?!\n]{0,40} )?(talk|chat|meet|sync|hop on|jump on|catch up|discuss)|(quick|short) (call|sync|chat|catch-?up)|find a time|grab (a )?(coffee|lunch)|(ob|dass|wenn) wir ([^.?!\n]{0,60} )?(sprechen|besprechen|telefonieren|quatschen|treffen|austauschen|connecten|callen|zusammensetzen|durchgehen|abstimmen|syncen|einplanen|ansetzen|nachholen) (können|könnten|sollen|sollten|wollen|würden|müssen|müssten)|(session|meeting|call|termin|treffen|workshop|jour fixe|sync|1:1|austausch|abstimmung|kaffee|lunch|onboarding|schulung|einführung|demo|walkthrough|brainstorming|kick-?off)s? ([^.?!\n]{0,20} )?(machen|ansetzen|einplanen|einstellen|vereinbaren|ausmachen|nachholen|aufsetzen)|(set up|schedule|book) (a |an )?(call|meeting|session|sync|chat)|\b(termin|call|telko|telefonat|gespräch|meeting|session|treffen|zoom|teams-?call|google meet|videocall|austausch|kaffee|sync|1:1|jour fixe)\b[^.!\n]{0,40}\?|(lust|bock|zeit) auf (ein|einen|nen|n|'n)? ?(call|gespräch|kaffee|treffen|austausch|lunch|mittagessen|telefonat|meeting|session)|zusammen (drauf|drüber|rein)?(schauen|gucken|sprechen|setzen|anschauen)|(mal|kurz) (drüber|darüber) (sprechen|quatschen|reden|telefonieren)|(sprechen|telefonieren|reden|quatschen) wir (mal|kurz|morgen|nächste|diese|heute)|meld(e)? dich,? wenn du zeit hast|wenn du (mal )?zeit hast"#

    var isNewsSite: Bool { ContextSignals.newsHosts.contains { host.contains($0) } }

    // MARK: News über die Form erkennen (jede Seite, nicht nur bekannte Nachrichtenseiten)
    // Gilt als News: ein Link, der wie ein Artikel aussieht · eine Schlagzeile (auch in Zeile 2/3 einer Link-Vorschau)
    // · ein geteilter Social-Post · ein Screenshot eines Posts/Artikels mit Nachrichten-Wort.
    // Nie: Eingabefelder, Fragen, Chat-Ton, Termine, Werbung/Rabatte, Meinungen, To-dos, Cookie-Banner, Navigation.

    static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
    static let rxURL = rx(#"(?:https?://)?(?:www\.)?((?:[a-z0-9-]+\.)+[a-z]{2,})(/[^\s<>"]*)?"#)
    /// Links auf Werkzeuge, Social Media, Shops – kein Artikel.
    static let rxWorkLink = rx(#"google\.com|asana|miro|canva|notion|figma|slack\.com|zoom\.|github|claude\.ai|spotify|calendar|outlook|dropbox|wetransfer|localhost|amazon\.|ebay|maps\.|docs\.|drive\.|atlassian|jira|confluence|linear\.app|apple\.com/|icloud"#)
    /// Redaktionelle Orte (Blog, Newsroom, Presse) schlagen Werkzeug-/Produkt-Ausschlüsse:
    /// newsroom.spotify.com, canva.com/newsroom/…, figma.com/blog/…, blog.google/products/…
    static let rxEditorialHost = rx(#"^(www\.)?(blog|news|newsroom|press|presse|stories)\."#)
    static let rxEditorialPath = rx(#"/(blog|newsroom|news|press|presse|pressemitteilungen?|press-releases?|stories)(/|$)"#)
    /// Seiten, die keine News sind – am Host …
    static let rxNoArticleHost = rx(#"^(www\.)?(help|support|hilfe|docs|developers?|status|accounts?|login|shop|store)\.|chefkoch|rezept|recipe|booking\.com|airbnb|expedia|wikipedia|zalando\.|amazon\.|ebay\.|etsy\.|idealo|mediamarkt|saturn\.de"#)
    /// … oder an einem GANZEN Pfad-Segment (nicht mehr Teilwort: „/tiktok-shop-umsatz“, „…-shopping-agent…“, „/products/“ im Google-Blog bleiben News).
    static let rxNoArticlePath = rx(#"/(shop|store|produkte?|products?|p|dp|cart|checkout|warenkorb|rezepte?|recipes?|hotels?|jobs?|karriere|stellenangebote?|help|hilfe|support|docs?|faq|login|signin|account|settings|pricing|preise|answer)(/|$|\?)"#)
    /// Social-Posts. Vorher matchte „x\.com“ auch netflix.com/dropbox.com – jetzt nur echte Hosts, plus Kurzlinks.
    static let rxSocial = rx(#"(?<![a-z0-9-])(x\.com/|twitter\.com/|threads\.(net|com)/|instagram\.com/(p|reels?)/|tiktok\.com/(@|t/)|vm\.tiktok\.com/|youtube\.com/(watch|shorts)|youtu\.be/|linkedin\.com/(posts|feed/update|pulse)|lnkd\.in/|bsky\.app/profile/[^/\s]+/post)"#)
    static let rxSocialHost = rx(#"^(www\.|mobile\.|m\.)?(x|twitter|threads|linkedin|instagram|tiktok|youtube|bsky)\.(com|net|app)"#)
    static let rxArticlePath = rx(#"/[^/\s]*[a-z0-9äöü]-[a-z0-9äöü]+-[a-z0-9äöü]+[^/\s]*|/(news|artikel|article|articles|news-releases|press|presse|wirtschaft|politik|marketing|tech|digital|medien|unternehmen|business|finanzen|story|stories|blog|newsroom)/|\.html?\b|/\d{5,}"#)
    /// Starke Nachrichten-Wörter: reichen überall, auch im internen Slack-Kanal.
    static let rxStrong = rx(#"stoppt\b|beendet\b.{0,40}\b(zusammenarbeit|kooperation|partnerschaft|geschäft)|holt sich\b|(als|wird) neue[rn]? [a-zäöüß-]*(chef|chefin|ceo|cmo|cco|cto|cfo|geschäftsführer|geschäftsführerin)\b|übernimmt|übernahme|acquir|stellenabbau|entläss|entlass|layoffs?\b|finanzierungsrunde|series [a-d]\b|funding|raises\b|raise at|börsengang|\bipo\b|insolven|verklagt|lawsuit|exklusiv|exclusive|breaking|eilmeldung|scoop|launcht|launch(es|ed|ing)\b|introducing|rolling out|rollt\b.{0,40}\baus\b|kündigt\b.{0,40}\ban\b|announce|is said to|in talks|replaces|stellt\b.{0,40}\b(ein|scharf)\b|streicht|trenn(t|en) (sich|uns)|zieht sich\b.{0,40}\bzurück|\bbans?\b|verbietet|shutting down|kills?\b|killing|deutschlandstart|now (live|available)|jetzt (auch )?(in|für alle|verfügbar|monetarisierbar)|ab heute|starting (today|in|january|february|march|april|may|june|july|august|september|october|november|december)"#)
    /// Alle Nachrichten-Wörter (stark + schwach). Schwache allein zählen nur außerhalb interner Kanäle.
    static let rxNewsWord = rx(#"übernimmt|übernahme|übernehmen|acquir|stellenabbau|entläss|entlass|layoffs?\b|milliard|millionen|\bmio\.|\bmrd\.|billion|\bdeal\b|funding|finanzierung|series [a-d]\b|raises?\b|börse|\bipo\b|umsatz|quartal|rekord|record|startet|starte\b|launch|introduc|rolling out|rollt\b|verfügbar|available|\blive\b|ab heute|ab sofort|ab (montag|dienstag|mittwoch|donnerstag|freitag|morgen|januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember)|starting|kommt (nach|auf|in|endlich)|monetarisier|knackt|passed|erreicht|\bhits\b|kauft|kaufen|buy(s|ing)\b|investier|verklagt|klage|lawsuit|\b(ceo|cmo|cco|cto|cfo|coo|chef|chefin)\b|geschäftsführ|vorstand|insolven|preiserhöhung|erhöht|verteuer|streicht|schließ(t|en)\b|stellt\b.{0,40}\b(ein|um|scharf|vor)\b|führt\b.{0,30}\bein\b|testet|kündigt|announce|raises|layoffs|neue[snr]? (feature|funktion|app|ki|ai|modell|kampagne)|kampagne|studie|umfrage|bericht|exklusiv|exclusive|breaking|scoop|offiziell|partnerschaft|kooperation|deutschlandstart|in deutschland|in der eu|in europa|öffnet|verliert|holt\b|wechselt|verlässt|removed|kills?\b|killing|shutting|\bbans?\b|verbiet|plant\b|plans to|planning|people familiar|reportedly|angeblich|insidern|replaces|ersetzt|confirms|trenn(t|en) (sich|uns)|is said to|in talks|schaltet|verkauf(t|en) ab|erstmals|first-ever|big news|neu:"#)
    static let rxHeadlineShape = rx(#"^[A-ZÄÖÜ0-9][^:?!\n]{2,70}:\s+\S|\s[–—-]\s(was|wie|warum|wer|so|das|darum|deshalb|what|why|how)\b"#)
    /// Dachzeile, die eine Doppelpunkt-Schlagzeile trägt („Exklusiv: …“). „To-dos: …“, „Hot take: …“ zählen nicht mehr.
    static let rxKicker = rx(#"^(exklusiv|exclusive|breaking|eilmeldung|scoop|neu|new|offiziell|bericht|studie|umfrage|report|insider|analyse)\b"#)
    static let rxChat = rx(#"\b(ich|du|mir|mich|dir|dich|kannst|könntest|bitte|danke|bro|digga|lol|hey|moin|hallo|hi|ok|okay|genau|achso|weißt|meinst|hast du|habt ihr|guck|schau mal|please|thanks|can you|could you|haha+|geil|lg|xd)\b"#)
    /// Nur echte Uhrzeiten/Termine – „31.01.“ oder „11.12.2026“ sind Daten, keine Uhrzeit.
    static let rxTime = rx(#"\b([01]?\d|2[0-3]):[0-5]\d\b|\b([01]?\d|2[0-3])\.[0-5]\d\s?uhr\b|\b\d{1,2}\s?uhr\b|\b(heute abend|morgen früh|meeting|termin|call um|treffen)\b"#)
    static let rxPromo = rx(#"rabatt|\d+\s?%\s?(auf|off|günstiger|rabatt)|\bcode\s+[a-z0-9]{3,}\b|gutschein|gratis versand|kostenlose[rn]? versand|jetzt (shoppen|kaufen|sichern|bestellen)|nur (noch )?(heute|bis)|early bird|black (week|friday)|cyber monday|\bsale\b|gewinnspiel|verlos|giveaway|markiere \d|kommentiere mit|shop now|in den warenkorb"#)
    static let rxOpinion = rx(#"unpopular opinion|hot take|change my mind|unbeliebte meinung|meine meinung|ich finde|geht nur mir|bin ich der einzige|am i the only|thoughts\?|controversial"#)
    static let rxTodo = rx(#"\[ ?\]|\[x\]|☐|☑|\btodo\b|\bto-?dos?\b|\baction items?\b|\bagenda\b"#)
    static let rxJob = rx(#"\((m|w|d|f)/(m|w|d|f)/(m|w|d|f|x)\)|\(all genders\)|we'?re hiring|wir suchen (dich|eine?n?)|stellenanzeige|werkstudent|bewirb dich|apply now|join our team"#)
    static let rxJobHost = rx(#"stepstone\.|indeed\.|glassdoor\.|kununu\.|join\.com|xing\.com/jobs|linkedin\.com/jobs|/(stellenangebote?|jobs?|karriere|careers?)(/|$|-|\?)"#)
    static let rxChrome = rx(#"cookies?\b|alle akzeptieren|accept all|datenschutzeinstellungen|zustimmen und weiter|newsletter abonnieren|jetzt registrieren|anmelden um"#)
    /// Kopf/Fuß eines Post-Screenshots: „@sama · 4h“, „Name @handle“, „12,4K Reposts“, „♡ 8,1K“, „1.832 reactions“.
    static let rxPostChrome = rx(#"(?m)(^|\s)@[a-z0-9_.]{2,30}\s*([·•]|$)|[·•]\s*\d+\s?(h|std\.?|min|m|d|tag|tage)\b|\b\d+([.,]\d+)?\s?(k|tsd\.?|mio\.?|m)?\s?(likes|reposts|retweets|views|aufrufe|reactions|reaktionen|kommentare|comments|shares)\b|[♡♥❤]️?\s?\d|💬\s?\d|🔁\s?\d|•\s?(1st|2nd|3rd)\b|\bvor \d+ (stunden|minuten|tagen)\b|\d+ (hours|minutes) ago"#)
    /// Quellen-Zeile (Slack-Linkvorschau, Kopf eines Zeitungs-Screenshots).
    static let sourceNames = #"handelsblatt|pr ?newswire|kress(\.de)?|heise( online)?|bloomberg|the information|musikwoche|ots(\.at)?|the verge|(der )?spiegel\+?|t3n|horizont(\.net)?|business insider( deutschland)?|manager ?magazin|lead( digital)?|w&v|meedia|reuters|techcrunch|adweek|axios|wired|the keyword|tiktok newsroom|newsroom|pressemitteilung|presseschau|faz|süddeutsche( zeitung)?|zeit online|tagesschau|n-tv|golem(\.de)?|gründerszene|morning brew|lebensmittel ?zeitung|absatzwirtschaft|onlinemarketing\.de|cnbc|engadget|9to5mac|financial times|wall street journal|wsj|new york times|digiday|the decoder"#
    static let rxSourceLine = rx("^(" + sourceNames + #")\b[\s/|·•–-]*.{0,40}$"#)
    static let rxSourceMention = rx(#"\b(bei|im|in der|laut|via|steht (im|in der|bei)|kam heute im|gelesen (im|bei|auf)|auf)\s+(the\s+)?("# + sourceNames + #"|x|linkedin|threads)\b"#)
    static let rxNewsChannel = rx(#"(redaktion|editorial|content)[_ -]?(themen|topics|ideen|ideas)|\bnews\b|presseschau|branchennews|themensammlung|themen[_ -]?ideen|weitergeleitet (aus|von)"#)
    static let rxQuestionStart = rx(#"^(wer|was|wie|wo|wann|warum|wieso|welche[rsnm]?|hat|habt|hast|kann|kannst|soll|sollen|gibt|ist|sind|who|what|how|where|when|why|does|do|is|are|can)\b"#)

    static func hit(_ r: NSRegularExpression, _ t: String) -> Bool { r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
    static func urls(in t: String) -> [(host: String, path: String, full: String)] {
        rxURL.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { m in
            guard let h = Range(m.range(at: 1), in: t), let full = Range(m.range, in: t) else { return nil }
            let path = Range(m.range(at: 2), in: t).map { String(t[$0]) } ?? ""
            let host = String(t[h]).lowercased()
            guard host.range(of: #"\.(de|com|net|org|io|ai|co|news|at|ch|uk|fr|eu|tv|fm|me|app|dev|info|biz|media|digital|tech|online|us|it|es|nl|in|google)$"#, options: .regularExpression) != nil else { return nil }
            return (host, path, String(t[full]))
        }
    }
    /// Host+Pfad („help.instagram.com/123“) → keine News-Seite? Redaktionelle Orte gewinnen immer.
    static func noArticle(_ hostPath: String) -> Bool {
        let h = hostPath.split(separator: "/", maxSplits: 1).first.map(String.init) ?? hostPath
        let path = String(hostPath.dropFirst(h.count))
        if hit(rxEditorialHost, h) || hit(rxEditorialPath, path) { return false }
        if hit(rxNoArticleHost, h) || hit(rxJobHost, hostPath) { return true }
        if hit(rxSocialHost, h) { return false }          // instagram.com/p/… ist ein Post, kein Shop
        return hit(rxNoArticlePath, path)
    }
    static func articleIn(_ pool: String) -> String? {
        for u in urls(in: pool) {
            let h = u.host + u.path
            if hit(rxSocial, h) { continue }
            let editorial = hit(rxEditorialHost, u.host) || hit(rxEditorialPath, u.path)
            if hit(rxWorkLink, u.host + "/") && !editorial && !h.contains("news.google") { continue }
            if noArticle(h) { continue }
            let newsHost = newsHosts.contains { u.host.contains($0) }
            if newsHost ? u.path.count > 8 : (editorial || hit(rxArticlePath, u.path)) { return u.full }
        }
        return nil
    }

    /// Artikel-Link in der Auswahl selbst (oder im Linkziel).
    var ownArticleLink: String? { ContextSignals.articleIn(subject + " " + link) }
    /// Artikel-Seite, auf der die Auswahl steht (nur bei Text, nicht bei Bildern).
    var pageArticleLink: String? { isImage ? nil : ContextSignals.articleIn(url) }
    /// Link auf einen Artikel/Pressetext (aus Auswahl, Linkziel oder – bei Text auf der Seite – der Seiten-URL).
    var articleLink: String? { ownArticleLink ?? pageArticleLink }

    var onSocialHost: Bool { ContextSignals.hit(ContextSignals.rxSocialHost, host) }
    var socialLinked: Bool { ContextSignals.hit(ContextSignals.rxSocial, subject + " " + link) }
    /// Geteilter Social-Post – als Link oder als Text auf der Plattform.
    var socialPost: Bool { socialLinked || (onSocialHost && subject.count >= 40 && !isEditable) }
    /// Screenshot/Kopie eines Posts (X, LinkedIn, Instagram, Threads, Bluesky, YouTube) – erkennbar an Handle, Zeit, Likes.
    var postShot: Bool {
        guard !isEditable, !onSocialHost else { return false }
        if ContextSignals.hit(ContextSignals.rxPostChrome, subject) { return true }
        // Instagram-/TikTok-Screenshot: erste Zeile nur ein Handle („aboutyou“, „lidl_de“)
        let l = newsLines
        if isImage, l.count >= 2, l[0].range(of: #"^@?[a-z0-9_.]{3,30}$"#, options: .regularExpression) != nil { return true }
        return false
    }
    /// Slack-Kanal für Themen (z. B. ein #themen-Kanal) – dort ist kleingeschriebene Schlagzeile mit Kommentar normal.
    var inNewsChannel: Bool {
        ContextSignals.hit(ContextSignals.rxNewsChannel, title) || ContextSignals.hit(ContextSignals.rxNewsChannel, String(subject.prefix(60)))
    }
    /// Interner Ort ohne News-Bezug: Slack-Kanal ≠ Themen-Kanal, Notizen/Aufgaben-Apps → nur starke Nachrichten-Wörter zählen.
    var internalContext: Bool {
        (app("slack", "teams") && !inNewsChannel) || app("notion", "notes", "notizen", "obsidian", "asana", "things", "todoist", "reminders", "erinnerungen")
    }
    /// Zeilen ohne Ticker-/Aufzählungszeichen und Anführungszeichen („+++ Lidl startet … +++“, „„Lufthansa …“).
    var newsLines: [String] {
        subject.replacingOccurrences(of: #"\s(\d{1,2}\.|\+\+\+)\s+(?=\p{Lu})"#, with: "\n", options: .regularExpression)
            .split(separator: "\n").map {
            String($0).replacingOccurrences(of: #"^[\s+\-–—•*#>„“"'»«‚‘]+|[\s+„“"'»«‚‘]+$"#, with: "", options: .regularExpression)
        }.filter { !$0.isEmpty }
    }
    /// Erste Quellen-Zeile („Handelsblatt“, „The Verge“, „SPIEGEL+“) in den ersten 3 Zeilen?
    var hasSourceLine: Bool { newsLines.prefix(3).contains { ContextSignals.hit(ContextSignals.rxSourceLine, $0) } }
    /// Satzanfang bis zum ersten ? ! , ; oder Gedankenstrich – der Kommentar dahinter („hab ich bei Adweek gesehen“) zählt nicht.
    static func lead(_ line: String) -> (text: String, question: Bool) {
        guard let r = line.range(of: #"[?!,;]|\s[–—-]\s"#, options: .regularExpression) else { return (line, false) }
        return (String(line[..<r.lowerBound]).trimmingCharacters(in: .whitespaces), line[r] == "?")
    }
    func headlineLine(_ line: String, anyCase: Bool) -> Bool {
        let (l, q) = ContextSignals.lead(line)
        let w = l.split(whereSeparator: { $0.isWhitespace })
        guard (4...30).contains(w.count), let c = l.first, anyCase || c.isUppercase || c.isNumber else { return false }
        if q && ContextSignals.hit(ContextSignals.rxQuestionStart, l) { return false }
        for r in [ContextSignals.rxChat, ContextSignals.rxOpinion, ContextSignals.rxPromo, ContextSignals.rxTodo] where ContextSignals.hit(r, l) { return false }
        if ContextSignals.hit(ContextSignals.rxStrong, l) { return true }
        if internalContext && !hasSourceLine && !postShot { return false }
        if ContextSignals.hit(ContextSignals.rxNewsWord, l) { return true }
        return ContextSignals.hit(ContextSignals.rxKicker, l) && ContextSignals.hit(ContextSignals.rxHeadlineShape, l)
    }
    /// Eine der ersten 3 Zeilen ist eine Schlagzeile (Zeile 2 bei „Quelle / Titel / Teaser“).
    var headline: Bool {
        let anyCase = inNewsChannel || postShot || hasSourceLine
        return newsLines.prefix(3).contains { headlineLine($0, anyCase: anyCase) }
    }
    /// Fließtext statt Navigation („Politik Ausland Panorama …“, „Beiträge Reels Markiert“).
    var proseLike: Bool { subject.split(whereSeparator: { $0.isWhitespace }).filter { $0.first?.isLowercase == true }.count >= 2 }

    /// Kein Chat, keine Bitte, keine Frage, kein Termin, keine Werbung/Meinung/To-do, nicht beim Tippen.
    var newsGuardsOK: Bool {
        if isEditable || looksLikeCode || looksLikeError { return false }
        if !host.isEmpty && ContextSignals.noArticle(host) { return false }
        // Fragezeichen/Uhrzeiten in Links (…/watch?v=…) zählen nicht
        let t = ContextSignals.rxURL.stringByReplacingMatches(in: subject, range: NSRange(subject.startIndex..., in: subject), withTemplate: " ")
        let head = String(t.prefix(240))
        for r in [ContextSignals.rxPromo, ContextSignals.rxOpinion, ContextSignals.rxTodo, ContextSignals.rxChrome, ContextSignals.rxJob] where ContextSignals.hit(r, head) { return false }
        let own = ownArticleLink != nil
        // Arbeitslink (Zoom, Asana, Canva-Design …) ohne Artikel → Orga, keine News
        if !own && !socialLinked && ContextSignals.urls(in: subject + " " + link).contains(where: {
            ContextSignals.hit(ContextSignals.rxWorkLink, $0.host + "/") && !ContextSignals.hit(ContextSignals.rxEditorialHost, $0.host) && !ContextSignals.hit(ContextSignals.rxEditorialPath, $0.path) }) { return false }
        // Eigener Artikel-/Post-Link oder Post-Screenshot: Kommentar daneben („krass“, „??“, „danke an alle“) ist egal
        if own || socialLinked || postShot || (hasSourceLine && headline) { return true }
        if ContextSignals.hit(ContextSignals.rxTime, head) { return false }
        if inNewsChannel && (headline || (ContextSignals.hit(ContextSignals.rxSourceMention, head) && ContextSignals.hit(ContextSignals.rxNewsWord, head))) { return true }
        if head.contains("?") {
            // Nur wenn die Frage vorn steht oder keine Schlagzeile da ist („… 3. Wetter: Schnee in Hamburg?“ im Newsletter ist ok)
            let first = head.split(whereSeparator: { ".!?\n".contains($0) }).first.map(String.init) ?? head
            let firstIsQuestion = head.dropFirst(first.count).first == "?"
            if firstIsQuestion || !headline { return false }
        }
        if ContextSignals.hit(ContextSignals.rxChat, head) && !socialPost && !headline { return false }
        return true
    }
    /// Welche Art News – nil, wenn es keine ist. Gründe: "artikel", "post", "vorschau", "schlagzeile", "nachrichtenseite", "text".
    var newsKind: String? {
        if isPageHeadline { return "artikelseite" }
        guard !subject.isEmpty || !link.isEmpty, newsGuardsOK else { return nil }
        let nw = ContextSignals.hit(ContextSignals.rxNewsWord, subject)
        if ownArticleLink != nil { return "artikel" }
        // Geteilter Post-Link (z. B. in Slack) ist immer News-Futter; Text auf der Plattform nur mit News-Wort oder Länge.
        if socialLinked && !onSocialHost { return "post" }
        if postShot && (nw || hasSourceLine) { return "post" }
        if hasSourceLine && headline { return "vorschau" }
        if socialPost && (nw || subject.count >= 140) { return "post" }
        if pageArticleLink != nil && proseLike { return "artikel" }
        if isNewsSite && subject.count >= 40 && !isImage && proseLike { return "nachrichtenseite" }
        if headline && subject.count <= 400 { return "schlagzeile" }
        if inNewsChannel && nw && ContextSignals.hit(ContextSignals.rxSourceMention, subject) { return "hinweis" }
        if subject.count >= 200 && count(["kündigt", "übernimmt", "übernahme", "acquir", "funding", "finanzierungsrunde", "breaking",
                      "rollout", "führt ein", "announce", "launcht", "startet heute", "laut einem bericht", "berichtet",
                      "milliarden", "millionen", "ceo", "quartal", "studie", "umfrage",
                      "billion", "quarter", "survey", "launches", "according to a report"]) >= 2 { return "text" }
        return nil
    }
    /// News = Nachrichtenseite mit echtem Text, oder Text mit mehreren starken Nachrichten-Signalen.
    var isNews: Bool {
        if newsKind != nil { return true }
        guard newsGuardsOK else { return false }
        if isNewsSite && subject.count >= 120 && proseLike { return true }
        guard subject.count >= 200 else { return false }
        return count(["kündigt", "übernimmt", "übernahme", "acquir", "funding", "finanzierungsrunde", "breaking",
                      "rollout", "führt ein", "announce", "launcht", "startet heute", "laut einem bericht", "berichtet",
                      "milliarden", "millionen", "ceo", "quartal", "studie", "umfrage",
                      "billion", "quarter", "survey", "launches", "according to a report"]) >= 2
    }

    // MARK: Entitäten in kurzem Text

    enum Entity: String { case url, email, phone, address, tracking, price, date, hashtag, handle, iban, card, emoji, person, org }

    /// Was ist dieser kurze Text? (nil = normaler Text)
    var entity: Entity? {
        let t = subject
        guard !t.isEmpty, t.count <= 120 else { return nil }
        let squeezed = t.replacingOccurrences(of: " ", with: "")
        if squeezed.range(of: #"^[A-Z]{2}\d{2}[A-Z0-9]{11,30}$"#, options: .regularExpression) != nil, Self.ibanOK(squeezed) { return .iban }
        if squeezed.range(of: #"^\d{13,19}$"#, options: .regularExpression) != nil, Self.luhn(squeezed), !t.contains(" ") || t.count <= 23 { return .card }
        if t.count <= 4, t.unicodeScalars.allSatisfy({ $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x238C) || [0x20, 0xFE0F, 0x200D].contains($0.value) }) { return .emoji }
        if t.range(of: #"^#[\p{L}\d_]{2,}$"#, options: .regularExpression) != nil { return .hashtag }
        if t.range(of: #"^@[\w.]{2,30}$"#, options: .regularExpression) != nil { return .handle }
        if squeezed.range(of: #"^(JJD\d{16,20}|\d{12,20}|1Z[0-9A-Z]{16}|[A-Z]{2}\d{9}DE)$"#, options: .regularExpression) != nil, words <= 1,
           has("sendung", "paket", "tracking", "dhl", "dpd", "hermes", "ups", "zustell", "lieferung", "parcel", "package", "shipment", "delivery") || site("dhl", "dpd", "hermes", "ups.com") || app("mail") { return .tracking }
        if t.range(of: #"^[\w.+-]+@[\w-]+\.[\w.-]+$"#, options: .regularExpression) != nil { return .email }
        if t.range(of: #"^(https?://)?([\w-]+\.)+[a-z]{2,}(/\S*)?$"#, options: [.regularExpression, .caseInsensitive]) != nil, words == 1 { return .url }
        if t.range(of: #"^[€$£]?\s?\d{1,6}([.,]\d{1,2})?\s?(€|eur|euro|\$|usd|chf|£)?$"#, options: [.regularExpression, .caseInsensitive]) != nil,
           t.range(of: #"[€$£]|eur|usd|chf"#, options: [.regularExpression, .caseInsensitive]) != nil { return .price }
        if t.range(of: #"^(\+|00|0)[\d \-/()]{6,18}$"#, options: .regularExpression) != nil { return .phone }
        if let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue | NSTextCheckingResult.CheckingType.date.rawValue),
           let m = det.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), m.range.length >= t.utf16.count * 2 / 3 {
            if m.resultType == .address { return .address }
            if m.resultType == .date, words <= 5 { return .date }
        }
        if t.range(of: #"\b\d{5}\s+\p{Lu}\p{Ll}+"#, options: .regularExpression) != nil, t.range(of: #"(str\.|straße|weg|platz|allee|gasse|damm|ring)\s*\d"#, options: [.regularExpression, .caseInsensitive]) != nil { return .address }
        // Name oder Firma: nur wenn der GANZE kurze Text der Name ist (nicht „Google führt neue KI-Suche ein“).
        if words <= 4, !t.contains(where: \.isNumber), t.split(separator: " ").allSatisfy({ $0.first?.isUppercase == true }) {
            if t.range(of: #"\b(GmbH|AG|SE|Inc\.?|Ltd\.?|KG|UG|Group|Holding)$"#, options: .regularExpression) != nil { return .org }
            // Im Satz einbetten, damit die Namenserkennung Kontext hat
            let probe = "Gestern habe ich mit \(t) gesprochen."
            let tagger = NLTagger(tagSchemes: [.nameType]); tagger.string = probe
            let r = probe.range(of: t)!
            var kinds: [NLTag] = []
            tagger.enumerateTags(in: r, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, _ in
                if let tag { kinds.append(tag) }; return true
            }
            if words >= 2, kinds.contains(.personalName) { return .person }
            if kinds.contains(.organizationName), words <= 3 { return .org }
        }
        return nil
    }

    static func ibanOK(_ s: String) -> Bool {
        let r = String(s.dropFirst(4) + s.prefix(4))
        var rem = 0
        for c in r {
            let v: Int
            if let d = c.wholeNumberValue { v = d } else if let a = c.asciiValue, a >= 65, a <= 90 { v = Int(a) - 55 } else { return false }
            rem = v >= 10 ? (rem * 100 + v) % 97 : (rem * 10 + v) % 97
        }
        return rem == 1
    }
    static func luhn(_ s: String) -> Bool {
        let d = s.compactMap(\.wholeNumberValue).reversed()
        let sum = d.enumerated().reduce(0) { acc, p in
            let (i, x) = p
            if i % 2 == 1 { let y = x * 2; return acc + (y > 9 ? y - 9 : y) }
            return acc + x
        }
        return sum % 10 == 0
    }
}
