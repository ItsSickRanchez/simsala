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

/// Texte, die je nach Ausgabe variieren können.
enum Edition {
    static let isPublic = true
    static var reviews: String { T("einem Bewertungsportal wie G2 oder Capterra", "a review site like G2 or Capterra") }
    static var reviewsChip: String { T("Bewertungen", "Reviews") }
    static var adaptTitle: String { T("Für uns adaptieren", "Adapt for us") }
    static var adaptPrompt: String { T("Wie könnten wir das für unsere eigenen Kanäle adaptieren? Gib 3 konkrete Format-Ideen (Reel / Story / LinkedIn).", "How could we adapt this for our own channels? Give 3 concrete format ideas (Reel / Story / LinkedIn).") }
    static let keychain = "app.simsala.mac"
    static let dictation: [String] = []
}

struct QuickAction: Identifiable, Equatable {
    enum Kind: Equatable { case ask, skill(String), event, reminder, native(String) }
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
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? ocr.trimmingCharacters(in: .whitespacesAndNewlines) : t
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
    var mentionsDate: Bool {
        lower.range(of: #"\b\d{1,2}\.\s?\d{1,2}\.|\b\d{1,2}:\d{2}\b|\b\d{1,2}\.\d{2}\s?uhr\b|\b\d{1,2}\s?uhr\b|\b(montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag|morgen|übermorgen|nächste woche|monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow|next week)\b|\b\d{1,2}\.\s?(januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember)|\b(january|february|march|april|june|july|august|september|october|november|december)\s\d{1,2}\b|\b\d{1,2}\s?pm\b|\b\d{1,2}am\b"#,
                    options: .regularExpression) != nil
    }
    var isNewsSite: Bool { ContextSignals.newsHosts.contains { host.contains($0) } }
    /// News = Nachrichtenseite mit echtem Text, oder Text mit mehreren starken Nachrichten-Signalen.
    /// (Früher reichten Wörter wie „google“ oder „update“ – deshalb kam „Was heißt das für uns?“ bei Logos und Rezepten.)
    var isNews: Bool {
        if isNewsSite && subject.count >= 120 { return true }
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
