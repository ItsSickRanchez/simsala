// Simsala – kurze Beschreibung über der Auswahl („Maras Slack-Nachricht“, „Kalendereintrag“ …)
// Rein regelbasiert, damit es beim Bewegen der Maus sofort da ist.

import AppKit

enum Describe {
    struct Result { let icon: String; let text: String }

    static func element(_ el: AXUIElement) -> Result {
        let pid = AX.pid(el)
        let app = NSRunningApplication(processIdentifier: pid)
        let appName = app?.localizedName ?? ""
        let bundle = (app?.bundleIdentifier ?? "").lowercased()
        let url = AX.pageURL(el).flatMap(URL.init(string:))
        let host = (url?.host ?? "").lowercased().replacingOccurrences(of: "www.", with: "")
        let path = (url?.path ?? "").lowercased()
        let role = AX.role(el)
        let classes = ((AX.raw(el, "AXDOMClassList") as? [String]) ?? []).joined(separator: " ").lowercased()
        let text = AX.collectText(el, maxChars: 260, maxNodes: 300)
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let author = lines.first.flatMap { looksLikeName($0) ? $0 : nil }
        let lowerApp = appName.lowercased()
        func site(_ h: String...) -> Bool { h.contains { host.contains($0) } }
        func isApp(_ n: String...) -> Bool { n.contains { lowerApp.contains($0) || bundle.contains($0) } }

        // — Kommunikation
        if site("slack.com") || isApp("slack") {
            if classes.contains("thread") { return .init(icon: "bubble.left.and.bubble.right.fill", text: "Slack-Thread") }
            if let a = author, lines.count > 1 { return .init(icon: "bubble.left.fill", text: "\(genitive(a)) Slack-Nachricht") }
            if classes.contains("message") || lines.count > 1 { return .init(icon: "bubble.left.fill", text: "Slack-Nachricht") }
            return generic(role, el, source: "Slack")
        }
        if site("teams.microsoft") || isApp("teams") {
            if let a = author, lines.count > 1 { return .init(icon: "bubble.left.fill", text: "\(genitive(a)) Teams-Nachricht") }
        }
        if site("web.whatsapp") || isApp("whatsapp") { return .init(icon: "message.fill", text: author.map { "\(genitive($0)) WhatsApp" } ?? "WhatsApp-Chat") }
        if site("mail.google", "outlook") || isApp("com.apple.mail", "outlook", "spark", "superhuman") {
            if let a = author, lines.count > 1 { return .init(icon: "envelope.fill", text: "E-Mail von \(firstName(a))") }
            return .init(icon: "envelope.fill", text: "E-Mail")
        }

        // — Kalender
        if site("calendar.google", "outlook.office.com/calendar", "calendar.notion") || isApp("ical", "calendar", "kalender", "fantastical", "cron") {
            let hasTime = text.range(of: #"\b\d{1,2}[:.]\d{2}\b"#, options: .regularExpression) != nil
            let days = ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag",
                        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
            let dayCount = days.filter { text.lowercased().contains($0) }.count
            if hasTime && lines.count <= 6 { return .init(icon: "calendar.badge.clock", text: "Kalendereintrag") }
            if dayCount >= 2 { return .init(icon: "calendar", text: "Kalenderwoche") }
            return .init(icon: "calendar", text: dayCount == 1 ? "Kalendertag" : "Kalender")
        }

        // — Websites
        if site("news.google") { return .init(icon: "newspaper.fill", text: role == "AXLink" || lines.count > 1 ? "Google-News-Artikel" : "Google News") }
        if site("x.com", "twitter.com") {
            let handle = text.range(of: #"@[A-Za-z0-9_]{2,15}"#, options: .regularExpression).map { String(text[$0]) }
            return .init(icon: "bubble.left.fill", text: handle.map { "Post von \($0)" } ?? "Post auf X")
        }
        if site("linkedin.com") { return .init(icon: "person.2.fill", text: author.map { "\(genitive($0)) LinkedIn-Post" } ?? "LinkedIn-Post") }
        if site("instagram.com") {
            if path.contains("/reel") { return .init(icon: "play.rectangle.fill", text: "Instagram-Reel") }
            if path.contains("/p/") { return .init(icon: "photo.fill", text: "Instagram-Post") }
            return .init(icon: "person.crop.square", text: "Instagram-Profil")
        }
        if site("tiktok.com") { return .init(icon: "play.rectangle.fill", text: "TikTok-Video") }
        if site("youtube.com", "youtu.be") { return .init(icon: "play.rectangle.fill", text: role == "AXLink" ? "YouTube-Video" : "YouTube") }
        if site("docs.google.com") {
            if path.contains("/spreadsheets") { return .init(icon: "tablecells", text: ["AXCell", "AXRow"].contains(role) ? "Tabellenzelle" : "Google-Sheets-Tabelle") }
            if path.contains("/presentation") { return .init(icon: "rectangle.on.rectangle", text: "Google-Slides-Folie") }
            return .init(icon: "doc.text.fill", text: "Google-Doc")
        }
        if site("notion.so", "notion.site") || isApp("notion") { return .init(icon: "doc.richtext", text: "Notion-Seite") }
        if site("app.asana.com") || isApp("asana") { return .init(icon: "checklist", text: "Asana-Task") }
        if site("github.com") { return .init(icon: "chevron.left.forwardslash.chevron.right", text: path.contains("/pull/") ? "Pull Request" : "GitHub") }
        if site("figma.com") || isApp("figma") { return .init(icon: "paintbrush.fill", text: "Figma-Design") }
        if site("canva.com") || isApp("canva") { return .init(icon: "paintbrush.fill", text: "Canva-Design") }
        if site("maps.google", "google.com/maps") || isApp("maps", "karten") { return .init(icon: "mappin.and.ellipse", text: "Ort auf der Karte") }
        if site("amazon.") { return .init(icon: "cart.fill", text: "Amazon-Produkt") }
        if site("chatgpt.com", "claude.ai", "gemini.google", "grok.com") { return .init(icon: "sparkles", text: "KI-Chat") }
        let newsHosts = ["spiegel.de", "zeit.de", "faz.net", "sueddeutsche", "handelsblatt", "t3n.de", "heise.de", "golem.de",
                         "techcrunch", "theverge", "wired", "bbc.", "nytimes", "tagesschau", "welt.de", "manager-magazin",
                         "businessinsider", "horizont.net", "wuv.de", "meedia", "kress.de"]
        if newsHosts.contains(where: { host.contains($0) }) && lines.count > 1 {
            return .init(icon: "newspaper.fill", text: "Artikel · \(prettyHost(host))")
        }

        // — Mac-Apps
        if isApp("notes", "notizen") { return .init(icon: "note.text", text: "Notiz") }
        if isApp("finder") { return .init(icon: "folder.fill", text: role == "AXImage" || role == "AXCell" || role == "AXRow" ? "Datei" : "Finder") }
        if isApp("numbers", "excel") { return .init(icon: "tablecells", text: "Tabelle") }
        if isApp("xcode", "visual studio code", "cursor", "terminal", "iterm") { return .init(icon: "chevron.left.forwardslash.chevron.right", text: "Code") }
        if isApp("preview", "vorschau", "acrobat") { return .init(icon: "doc.fill", text: "Dokument") }
        if isApp("messages", "nachrichten") { return .init(icon: "message.fill", text: author.map { "Nachricht von \(firstName($0))" } ?? "Nachricht") }
        if isApp("claude") { return .init(icon: "sparkles", text: "Claude-Chat") }

        return generic(role, el, source: host.isEmpty ? appName : prettyHost(host))
    }

    private static func generic(_ role: String, _ el: AXUIElement, source: String) -> Result {
        let src = source.isEmpty ? "" : " · \(source)"
        switch role {
        case "AXImage": return .init(icon: "photo", text: "Bild\(src)")
        case "AXLink": return .init(icon: "link", text: "Link\(src)")
        case "AXButton", "AXPopUpButton", "AXMenuButton": return .init(icon: "hand.tap", text: "Button" + (AX.label(el).map { ": \($0.prefix(24))" } ?? ""))
        case "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField": return .init(icon: "character.cursor.ibeam", text: "Eingabefeld\(src)")
        case "AXHeading": return .init(icon: "textformat.size", text: "Überschrift\(src)")
        case "AXTable", "AXGrid", "AXOutline": return .init(icon: "tablecells", text: "Tabelle\(src)")
        case "AXRow", "AXCell": return .init(icon: "tablecells", text: "Zeile\(src)")
        case "AXList": return .init(icon: "list.bullet", text: "Liste\(src)")
        case "AXWebArea": return .init(icon: "globe", text: "Webseite\(src)")
        case "AXWindow": return .init(icon: "macwindow", text: "Fenster\(src)")
        case "AXStaticText": return .init(icon: "text.alignleft", text: "Text\(src)")
        case "AXCheckBox": return .init(icon: "checkmark.square", text: "Checkbox")
        case "AXToolbar": return .init(icon: "menubar.rectangle", text: "Werkzeugleiste\(src)")
        default: return .init(icon: "square.dashed", text: source.isEmpty ? "Bereich" : "Abschnitt\(src)")
        }
    }

    /// „Mara Schulz“ → true; „Ja, Rohschnitt steht.“ → false
    private static func looksLikeName(_ s: String) -> Bool {
        guard s.count >= 2, s.count <= 36, s.rangeOfCharacter(from: .decimalDigits) == nil else { return false }
        if s.contains(where: { ":.!?,;()/@#".contains($0) }) { return false }
        let words = s.split(separator: " ")
        guard (1...4).contains(words.count) else { return false }
        let particles: Set<String> = ["de", "van", "von", "der", "den", "la", "le", "da", "di"]
        return words.allSatisfy { w in particles.contains(w.lowercased()) || (w.first?.isUppercase ?? false) }
    }

    private static func firstName(_ s: String) -> String { String(s.split(separator: " ").first ?? Substring(s)) }

    /// „Mara“ → „Maras“, „Jonas“ → „Jonas’“
    private static func genitive(_ full: String) -> String {
        let n = firstName(full)
        guard let last = n.lowercased().last else { return n }
        return "sßxz".contains(last) ? n + "’" : n + "s"
    }

    private static func prettyHost(_ h: String) -> String {
        let parts = h.split(separator: ".")
        guard parts.count >= 2 else { return h }
        let name = parts[parts.count - 2]
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}
