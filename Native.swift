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
            guard let img = await image(ctx) else { return fail(T("Kein Bild erfasst.", "No image captured.")) }
            let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
            let url = dir.appendingPathComponent(fileName(ctx) + ".png")
            guard write(img, to: url) else { return fail(T("Speichern hat nicht geklappt.", "Saving didn’t work.")) }
            return Outcome(ok: true, text: T("In Downloads gesichert", "Saved to Downloads"), link: url)
        case "copy_image":
            guard let img = await image(ctx) else { return fail(T("Kein Bild erfasst.", "No image captured.")) }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([NSImage(cgImage: img, size: .zero)])
            return Outcome(ok: true, text: T("Bild kopiert", "Image copied"))
        case "copy_text":
            copy(subject); return Outcome(ok: true, text: T("Kopiert", "Copied"))
        case "copy_ocr":
            let t = ctx.sense?.ocr ?? ""
            guard !t.isEmpty else { return fail(T("Kein Text im Bild erkannt.", "No text found in the image.")) }
            copy(t); return Outcome(ok: true, text: T("Text aus dem Bild kopiert", "Text from the image copied"))
        case "copy_iban":
            copy(subject.replacingOccurrences(of: " ", with: "")); return Outcome(ok: true, text: T("IBAN ohne Leerzeichen kopiert", "IBAN copied without spaces"))
        case "check_iban":
            let i = subject.replacingOccurrences(of: " ", with: "").uppercased()
            guard ContextSignals.ibanOK(i) else { return fail(T("Prüfsumme stimmt nicht – Tippfehler?", "Checksum doesn’t match – typo?")) }
            let blz = i.hasPrefix("DE") && i.count == 22 ? T(" · BLZ \(i.dropFirst(4).prefix(8))", " · bank code \(i.dropFirst(4).prefix(8))") : ""
            return Outcome(ok: true, text: T("Prüfsumme stimmt · Land \(i.prefix(2))\(blz) (lokal geprüft)", "Checksum OK · country \(i.prefix(2))\(blz) (checked locally)"))
        case "copy_url":
            guard !ctx.pageURL.isEmpty else { return fail(T("Keine Adresse gefunden.", "No address found.")) }
            copy(ctx.pageURL); return Outcome(ok: true, text: T("Link kopiert", "Link copied"))
        case "copy_link":
            let l = s.link.isEmpty ? ctx.pageURL : s.link
            guard !l.isEmpty else { return fail(T("Kein Link gefunden.", "No link found.")) }
            copy(l); return Outcome(ok: true, text: T("Link kopiert", "Link copied"))
        case "open_text_url":
            let raw = subject.hasPrefix("http") ? subject : "https://" + subject
            guard let u = URL(string: raw) else { return fail(T("Das ist keine gültige Adresse.", "That’s not a valid address.")) }
            NSWorkspace.shared.open(u); return Outcome(ok: true, text: T("Geöffnet", "Opened"), link: u)
        case "show_barcode", "copy_barcode":
            let p = ctx.sense?.barcode ?? ""
            guard !p.isEmpty else { return fail(T("Kein Code erkannt.", "No code detected.")) }
            if what == "copy_barcode" { copy(p); return Outcome(ok: true, text: T("Inhalt kopiert", "Content copied")) }
            let u = URL(string: p).flatMap { ["http", "https"].contains($0.scheme ?? "") ? $0 : nil }
            return Outcome(ok: true, text: T("Code enthält: \(p.prefix(140))", "Code contains: \(p.prefix(140))"), link: u)
        case "share":
            return await shareSheet(ctx)
        case "lens":
            return await lens(ctx)
        case "shopping":
            return await shoppingList(ctx)
        case "remind_later":
            return await reminder(title: T("Nochmal ansehen: ", "Look again: ") + (ctx.windowTitle ?? ctx.label), note: ctx.pageURL, days: 7)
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
                guard let u = URL(string: s2) else { return fail(T("Konnte den Link nicht bauen.", "Couldn’t build the link.")) }
                NSWorkspace.shared.open(u)
                return Outcome(ok: true, text: T("Geöffnet", "Opened"))
            }
            return fail(T("Unbekannte Aktion.", "Unknown action."))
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
        let dir = root.appendingPathComponent(T("Für später", "For later")).appendingPathComponent(folder)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = fileName(ctx)
        var md = "---\nquelle: \(ctx.appName)\n"
        if !ctx.pageURL.isEmpty { md += "url: \(ctx.pageURL)\n" }
        md += "erstellt: \(ISO8601DateFormatter().string(from: Date()))\ntags: [simsala, \(folder.lowercased())]\n---\n\n"
        md += "# \(ctx.windowTitle?.isEmpty == false ? ctx.windowTitle! : ctx.label)\n\n"
        if !ctx.pageURL.isEmpty { md += T("[Zur Quelle]", "[Source]") + "(\(ctx.pageURL))\n\n" }
        if let img = await image(ctx), write(img, to: dir.appendingPathComponent(name + ".png")) {
            md += "![[\(name).png]]\n\n"
        }
        let excerpt = ctx.text.prefix(6000)
        if !excerpt.isEmpty { md += excerpt + "\n" }
        let file = dir.appendingPathComponent(name + ".md")
        guard (try? md.write(to: file, atomically: true, encoding: .utf8)) != nil else { return fail(T("Speichern hat nicht geklappt.", "Saving didn’t work.")) }
        var link: URL = file
        if let vault {
            let rel = file.path.replacingOccurrences(of: vault.path + "/", with: "")
            var c = URLComponents(); c.scheme = "obsidian"; c.host = "open"
            c.queryItems = [URLQueryItem(name: "vault", value: vault.lastPathComponent), URLQueryItem(name: "file", value: rel)]
            link = c.url ?? file
        }
        return Outcome(ok: true, text: T("Gemerkt unter „Für später/\(folder)“", "Saved under “For later/\(folder)”"), link: link)
    }

    @MainActor
    private static func shareSheet(_ ctx: CaptureContext) async -> Outcome {
        var items: [Any] = []
        if let img = await image(ctx) { items.append(NSImage(cgImage: img, size: .zero)) }
        if let u = URL(string: ctx.pageURL), !ctx.pageURL.isEmpty { items.append(u) }
        guard !items.isEmpty,
              let view = NSApp.windows.first(where: { $0.isVisible && $0.isKeyWindow })?.contentView
                ?? NSApp.windows.first(where: { $0.isVisible && $0.level.rawValue > 0 })?.contentView
        else { return fail(T("Nichts zum Teilen gefunden.", "Nothing to share found.")) }
        let picker = NSSharingServicePicker(items: items)
        picker.show(relativeTo: NSRect(x: view.bounds.midX, y: view.bounds.maxY - 60, width: 1, height: 1), of: view, preferredEdge: .minY)
        return Outcome(ok: true, text: T("Teilen geöffnet", "Share menu opened"))
    }

    /// Google Lens: mit Bild-URL direkt, sonst Bild kopieren und die Bildsuche öffnen (⌘V).
    private static func lens(_ ctx: CaptureContext) async -> Outcome {
        if let el = ctx.element, let src = AX.url(el), src.hasPrefix("http"),
           let u = URL(string: "https://lens.google.com/uploadbyurl?url=" + (src.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? src)) {
            NSWorkspace.shared.open(u); return Outcome(ok: true, text: T("Google Lens geöffnet", "Google Lens opened"))
        }
        guard let img = await image(ctx) else { return fail(T("Kein Bild erfasst.", "No image captured.")) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([NSImage(cgImage: img, size: .zero)])
        NSWorkspace.shared.open(URL(string: "https://www.google.com/?olud")!)
        return Outcome(ok: true, text: T("Bild kopiert – in der Google-Bildersuche mit ⌘V einfügen", "Image copied – paste it into Google image search with ⌘V"))
    }

    private static let store = EKEventStore()

    private static func reminder(title: String, note: String, days: Int) async -> Outcome {
        guard (try? await store.requestFullAccessToReminders()) == true else {
            return fail(T("Erinnerungen nicht freigegeben – Systemeinstellungen → Datenschutz → Erinnerungen → Simsala.", "Reminders access not granted – System Settings → Privacy & Security → Reminders → Simsala."))
        }
        let r = EKReminder(eventStore: store)
        r.title = String(title.prefix(120)); r.notes = note
        r.calendar = store.defaultCalendarForNewReminders()
        let due = Calendar.current.date(byAdding: .day, value: days, to: Date())!
        r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: due)
        do { try store.save(r, commit: true) } catch { return fail(T("Konnte die Erinnerung nicht anlegen.", "Couldn’t create the reminder.")) }
        return Outcome(ok: true, text: T("Erinnerung in \(days) Tagen angelegt", "Reminder set for \(days) days from now"), link: URL(string: "x-apple-reminderkit://"))
    }

    /// Zutaten aus dem Rezept → Liste „Einkaufsliste“ in Erinnerungen (wird bei Bedarf angelegt).
    private static func shoppingList(_ ctx: CaptureContext) async -> Outcome {
        let recipe = "\(ctx.windowTitle ?? "")\n\(ctx.text.prefix(5000))"
        let prompt = T("""
        Lies aus diesem Rezept die Zutatenliste heraus. Jede Zutat als eigener Eintrag mit Menge vorn, z. B. "200 g Spaghetti", \
        in der Sprache des Rezepts. Salz, Pfeffer, Öl und Wasser weglassen. Antworte NUR mit einem JSON-Array aus Strings. Keine Zutaten → [].

        REZEPT:
        \(recipe)
        """, """
        Extract the ingredient list from this recipe. Each ingredient as its own entry with the quantity first, e.g. "200 g spaghetti", \
        in the language of the recipe. Leave out salt, pepper, oil and water. Reply ONLY with a JSON array of strings. No ingredients → [].

        RECIPE:
        \(recipe)
        """)
        guard let raw = await QuickComplete.run(prompt, timeout: 12),
              let a = raw.firstIndex(of: "["), let b = raw.lastIndex(of: "]"),
              let items = (try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8))) as? [String] else {
            return fail(T("Konnte die Zutaten nicht lesen – markier am besten die Zutatenliste.", "Couldn’t read the ingredients – try selecting the ingredient list."))
        }
        guard !items.isEmpty else { return fail(T("Keine Zutaten gefunden – markier die Zutatenliste.", "No ingredients found – select the ingredient list.")) }
        guard (try? await store.requestFullAccessToReminders()) == true else {
            return fail(T("Erinnerungen nicht freigegeben – Systemeinstellungen → Datenschutz → Erinnerungen → Simsala.", "Reminders access not granted – System Settings → Privacy & Security → Reminders → Simsala."))
        }
        let list: EKCalendar = store.calendars(for: .reminder).first { ["einkaufsliste", "einkauf", "einkaufen", "shopping", "shopping list", "groceries", "grocery list"].contains($0.title.lowercased()) } ?? {
            let c = EKCalendar(for: .reminder, eventStore: store)
            c.title = T("Einkaufsliste", "Shopping List")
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
        do { try store.commit() } catch { return fail(T("Konnte die Liste nicht speichern.", "Couldn’t save the list.")) }
        return Outcome(ok: true, text: T("\(items.prefix(40).count) Zutaten auf „\(list.title)“", "\(items.prefix(40).count) ingredients added to “\(list.title)”"), link: URL(string: "x-apple-reminderkit://"))
    }
}
