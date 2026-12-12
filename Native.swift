// Simsala – Aktionen, die sofort lokal passieren (ohne Claude): sichern, kopieren, merken, öffnen, Einkaufsliste.

import AppKit
import EventKit

enum NativeActions {
    struct Outcome { var ok: Bool; var text: String; var link: URL? = nil }

    @MainActor
    static func perform(_ what: String, ctx: CaptureContext, title: String) async -> Outcome {
        let s = ctx.signals
        let subject = s.subject
        switch what {
        case "save_image":
            guard let img = await image(ctx) else { return fail("Kein Bild erfasst.") }
            let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
            let url = dir.appendingPathComponent(fileName(ctx) + ".png")
            guard write(img, to: url) else { return fail("Speichern hat nicht geklappt.") }
            return Outcome(ok: true, text: "In Downloads gesichert", link: url)
        case "copy_image":
            guard let img = await image(ctx) else { return fail("Kein Bild erfasst.") }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([NSImage(cgImage: img, size: .zero)])
            return Outcome(ok: true, text: "Bild kopiert")
        case "copy_text":
            copy(subject); return Outcome(ok: true, text: "Kopiert")
        case "copy_ocr":
            let t = ctx.sense?.ocr ?? ""
            guard !t.isEmpty else { return fail("Kein Text im Bild erkannt.") }
            copy(t); return Outcome(ok: true, text: "Text aus dem Bild kopiert")
        case "copy_iban":
            copy(subject.replacingOccurrences(of: " ", with: "")); return Outcome(ok: true, text: "IBAN ohne Leerzeichen kopiert")
        case "check_iban":
            let i = subject.replacingOccurrences(of: " ", with: "").uppercased()
            guard ContextSignals.ibanOK(i) else { return fail("Prüfsumme stimmt nicht – Tippfehler?") }
            let blz = i.hasPrefix("DE") && i.count == 22 ? " · BLZ \(i.dropFirst(4).prefix(8))" : ""
            return Outcome(ok: true, text: "Prüfsumme stimmt · Land \(i.prefix(2))\(blz) (lokal geprüft)")
        case "copy_url":
            guard !ctx.pageURL.isEmpty else { return fail("Keine Adresse gefunden.") }
            copy(ctx.pageURL); return Outcome(ok: true, text: "Link kopiert")
        case "copy_link":
            let l = s.link.isEmpty ? ctx.pageURL : s.link
            guard !l.isEmpty else { return fail("Kein Link gefunden.") }
            copy(l); return Outcome(ok: true, text: "Link kopiert")
        case "open_text_url":
            let raw = subject.hasPrefix("http") ? subject : "https://" + subject
            guard let u = URL(string: raw) else { return fail("Das ist keine gültige Adresse.") }
            NSWorkspace.shared.open(u); return Outcome(ok: true, text: "Geöffnet", link: u)
        case "show_barcode", "copy_barcode":
            let p = ctx.sense?.barcode ?? ""
            guard !p.isEmpty else { return fail("Kein Code erkannt.") }
            if what == "copy_barcode" { copy(p); return Outcome(ok: true, text: "Inhalt kopiert") }
            let u = URL(string: p).flatMap { ["http", "https"].contains($0.scheme ?? "") ? $0 : nil }
            return Outcome(ok: true, text: "Code enthält: \(p.prefix(140))", link: u)
        case "share":
            return await shareSheet(ctx)
        case "lens":
            return await lens(ctx)
        case "shopping":
            return await shoppingList(ctx)
        case "remind_later":
            return await reminder(title: "Nochmal ansehen: \(ctx.windowTitle ?? ctx.label)", note: ctx.pageURL, days: 7)
        default:
            if what.hasPrefix("later:") { return await later(ctx, folder: String(what.dropFirst(6)), title: title) }
            if what.hasPrefix("open:") {
                let t = String(what.dropFirst(5))
                let enc = { (v: String) in v.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=?+#"))) ?? v }
                let digits = subject.filter { $0.isLetter || $0.isNumber || $0 == "+" }
                let tag = subject.trimmingCharacters(in: CharacterSet(charactersIn: "#@ "))
                let s2 = t.replacingOccurrences(of: "{text}", with: enc(String(subject.prefix(200))))
                    .replacingOccurrences(of: "{digits}", with: digits)
                    .replacingOccurrences(of: "{tag}", with: enc(tag))
                guard let u = URL(string: s2) else { return fail("Konnte den Link nicht bauen.") }
                NSWorkspace.shared.open(u)
                return Outcome(ok: true, text: "Geöffnet")
            }
            return fail("Unbekannte Aktion.")
        }
    }

    // MARK: Helfer

    private static func fail(_ t: String) -> Outcome { Outcome(ok: false, text: t) }
    private static func copy(_ t: String) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string)
    }
    private static func image(_ ctx: CaptureContext) async -> CGImage? {
        if let i = ctx.selectionImage { return i }
        return await Capturer.capture(rect: ctx.rect)
    }
    private static func write(_ img: CGImage, to url: URL) -> Bool {
        guard let d = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) else { return false }
        return (try? d.write(to: url)) != nil
    }
    private static func fileName(_ ctx: CaptureContext) -> String {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let base = (ctx.label.isEmpty ? ctx.appName : ctx.label)
            .replacingOccurrences(of: "[/:\\\\?*\"<>|#\\[\\]\\n]", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).prefix(40)
        return "Simsala \(df.string(from: Date())) \(base)".trimmingCharacters(in: .whitespaces)
    }

    /// „Für später“: Markdown-Notiz (Link, Titel, Auszug) + Bild in Obsidian bzw. ~/Documents/Simsala Notizen.
    private static func later(_ ctx: CaptureContext, folder: String, title: String) async -> Outcome {
        let (root, vault) = NoteSaver.target()
        let dir = root.appendingPathComponent("Für später").appendingPathComponent(folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = fileName(ctx)
        var md = "---\nquelle: \(ctx.appName)\n"
        if !ctx.pageURL.isEmpty { md += "url: \(ctx.pageURL)\n" }
        md += "erstellt: \(ISO8601DateFormatter().string(from: Date()))\ntags: [simsala, \(folder.lowercased())]\n---\n\n"
        md += "# \(ctx.windowTitle?.isEmpty == false ? ctx.windowTitle! : ctx.label)\n\n"
        if !ctx.pageURL.isEmpty { md += "[Zur Quelle](\(ctx.pageURL))\n\n" }
        if let img = await image(ctx), write(img, to: dir.appendingPathComponent(name + ".png")) {
            md += "![[\(name).png]]\n\n"
        }
        let excerpt = ctx.text.prefix(6000)
        if !excerpt.isEmpty { md += excerpt + "\n" }
        let file = dir.appendingPathComponent(name + ".md")
        guard (try? md.write(to: file, atomically: true, encoding: .utf8)) != nil else { return fail("Speichern hat nicht geklappt.") }
        var link: URL = file
        if let vault {
            let rel = file.path.replacingOccurrences(of: vault.path + "/", with: "")
            var c = URLComponents(); c.scheme = "obsidian"; c.host = "open"
            c.queryItems = [URLQueryItem(name: "vault", value: vault.lastPathComponent), URLQueryItem(name: "file", value: rel)]
            link = c.url ?? file
        }
        return Outcome(ok: true, text: "Gemerkt unter „Für später/\(folder)“", link: link)
    }

    @MainActor
    private static func shareSheet(_ ctx: CaptureContext) async -> Outcome {
        var items: [Any] = []
        if let img = await image(ctx) { items.append(NSImage(cgImage: img, size: .zero)) }
        if let u = URL(string: ctx.pageURL), !ctx.pageURL.isEmpty { items.append(u) }
        guard !items.isEmpty,
              let view = NSApp.windows.first(where: { $0.isVisible && $0.isKeyWindow })?.contentView
                ?? NSApp.windows.first(where: { $0.isVisible && $0.level.rawValue > 0 })?.contentView
        else { return fail("Nichts zum Teilen gefunden.") }
        let picker = NSSharingServicePicker(items: items)
        picker.show(relativeTo: NSRect(x: view.bounds.midX, y: view.bounds.maxY - 60, width: 1, height: 1), of: view, preferredEdge: .minY)
        return Outcome(ok: true, text: "Teilen geöffnet")
    }

    /// Google Lens: mit Bild-URL direkt, sonst Bild kopieren und die Bildsuche öffnen (⌘V).
    private static func lens(_ ctx: CaptureContext) async -> Outcome {
        if let el = ctx.element, let src = AX.url(el), src.hasPrefix("http"),
           let u = URL(string: "https://lens.google.com/uploadbyurl?url=" + (src.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? src)) {
            NSWorkspace.shared.open(u); return Outcome(ok: true, text: "Google Lens geöffnet")
        }
        guard let img = await image(ctx) else { return fail("Kein Bild erfasst.") }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([NSImage(cgImage: img, size: .zero)])
        NSWorkspace.shared.open(URL(string: "https://www.google.com/?olud")!)
        return Outcome(ok: true, text: "Bild kopiert – in der Google-Bildersuche mit ⌘V einfügen")
    }

    private static let store = EKEventStore()

    private static func reminder(title: String, note: String, days: Int) async -> Outcome {
        guard (try? await store.requestFullAccessToReminders()) == true else {
            return fail("Erinnerungen nicht freigegeben – Systemeinstellungen → Datenschutz → Erinnerungen → Simsala.")
        }
        let r = EKReminder(eventStore: store)
        r.title = String(title.prefix(120)); r.notes = note
        r.calendar = store.defaultCalendarForNewReminders()
        let due = Calendar.current.date(byAdding: .day, value: days, to: Date())!
        r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: due)
        do { try store.save(r, commit: true) } catch { return fail("Konnte die Erinnerung nicht anlegen.") }
        return Outcome(ok: true, text: "Erinnerung in \(days) Tagen angelegt", link: URL(string: "x-apple-reminderkit://"))
    }

    /// Zutaten aus dem Rezept → Liste „Einkaufsliste“ in Erinnerungen (wird bei Bedarf angelegt).
    private static func shoppingList(_ ctx: CaptureContext) async -> Outcome {
        let prompt = """
        Lies aus diesem Rezept die Zutatenliste heraus. Jede Zutat als eigener Eintrag mit Menge vorn, z. B. "200 g Spaghetti". \
        Salz, Pfeffer, Öl und Wasser weglassen. Antworte NUR mit einem JSON-Array aus Strings. Keine Zutaten → [].

        REZEPT:
        \(ctx.windowTitle ?? "")
        \(ctx.text.prefix(5000))
        """
        guard let raw = await QuickComplete.run(prompt, timeout: 12),
              let a = raw.firstIndex(of: "["), let b = raw.lastIndex(of: "]"),
              let items = (try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8))) as? [String] else {
            return fail("Konnte die Zutaten nicht lesen – markier am besten die Zutatenliste.")
        }
        guard !items.isEmpty else { return fail("Keine Zutaten gefunden – markier die Zutatenliste.") }
        guard (try? await store.requestFullAccessToReminders()) == true else {
            return fail("Erinnerungen nicht freigegeben – Systemeinstellungen → Datenschutz → Erinnerungen → Simsala.")
        }
        let list: EKCalendar = store.calendars(for: .reminder).first { ["einkaufsliste", "einkauf", "einkaufen", "shopping"].contains($0.title.lowercased()) } ?? {
            let c = EKCalendar(for: .reminder, eventStore: store)
            c.title = "Einkaufsliste"
            c.source = store.defaultCalendarForNewReminders()?.source ?? store.sources.first { $0.sourceType == .local } ?? store.sources.first!
            try? store.saveCalendar(c, commit: true)
            return c
        }()
        for i in items.prefix(40) {
            let r = EKReminder(eventStore: store)
            r.title = i; r.calendar = list
            if !ctx.pageURL.isEmpty { r.notes = ctx.pageURL }
            try? store.save(r, commit: false)
        }
        do { try store.commit() } catch { return fail("Konnte die Liste nicht speichern.") }
        return Outcome(ok: true, text: "\(items.prefix(40).count) Zutaten auf „\(list.title)“", link: URL(string: "x-apple-reminderkit://"))
    }
}
