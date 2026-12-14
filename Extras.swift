// Simsala – Extras: eigene Schnellaktionen, Sprache statt Tippen, Antwort einsetzen,
// Ergebnis-Links und „Als Notiz speichern“.

import AppKit
import Carbon.HIToolbox
import AVFoundation
import Speech
import SwiftUI

// MARK: - Eigene Schnellaktionen

struct CustomAction: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var title: String
    var prompt: String
}

enum CustomActions {
    static let changed = Notification.Name("CustomActionsChanged")
    static var all: [CustomAction] {
        get {
            guard let d = UserDefaults.standard.data(forKey: "customActions"),
                  let a = try? JSONDecoder().decode([CustomAction].self, from: d) else { return defaults }
            return a
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "customActions")
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }
    /// Startbeispiele – lassen sich in den Einstellungen ändern oder löschen.
    static let defaults: [CustomAction] = [
        CustomAction(title: T("Kürzer", "Shorter"), prompt: T("Schreib diesen Text halb so lang, gleicher Ton. Gib nur den fertigen Text aus.", "Rewrite this text at half the length, same tone. Output only the finished text.")),
        CustomAction(title: T("Freundlicher", "Friendlier"), prompt: T("Formuliere diesen Text freundlicher und nahbarer. Gib nur den fertigen Text aus.", "Rewrite this text to sound friendlier and more approachable. Output only the finished text.")),
        L10n.isGerman
            ? CustomAction(title: "Auf Englisch", prompt: "Übersetze das ins Englische. Gib nur die Übersetzung aus.")
            : CustomAction(title: "In German", prompt: "Translate this into German. Output only the translation."),
    ]
    static func quick(_ c: CustomAction) -> QuickAction {
        QuickAction(id: "custom:" + c.id, title: c.title, icon: "star", prompt: c.prompt)
    }
}

// MARK: - Sprache statt Tippen (Apple-Spracherkennung, läuft auf jedem Mac)

@MainActor
final class Dictation: ObservableObject {
    @Published var listening = false
    @Published var level: CGFloat = 0
    @Published var status: String?          // kurze Statuszeile über dem Eingabefeld
    var onText: ((String) -> Void)?
    var onFinish: ((String) -> Void)?
    var onDone: (() -> Void)?               // Diktat fertig, Text steht im Feld

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var silence: Timer?
    private var text = ""
    private var heardSomething = false

    func toggle() { listening ? stop(send: false) : start() }

    func start() {
        status = T("Mikrofon wird vorbereitet …", "Preparing microphone …")
        SFSpeechRecognizer.requestAuthorization { st in
            Task { @MainActor in
                switch st {
                case .authorized:
                    let ok = await AVCaptureDevice.requestAccess(for: .audio)
                    if ok { self.begin() }
                    else { self.status = T("Mikrofon nicht freigegeben – Systemeinstellungen → Datenschutz → Mikrofon → Simsala.", "Microphone access not granted – System Settings → Privacy & Security → Microphone → Simsala.") }
                default:
                    self.status = T("Spracherkennung nicht freigegeben – Systemeinstellungen → Datenschutz → Spracherkennung → Simsala.", "Speech recognition not granted – System Settings → Privacy & Security → Speech Recognition → Simsala.")
                }
            }
        }
    }

    private func begin() {
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: L10n.isGerman ? "de-DE" : "en-US")), rec.isAvailable else {
            status = T("Spracherkennung gerade nicht verfügbar (Internet?).", "Speech recognition unavailable right now (internet?)."); return
        }
        recognizer = rec
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.addsPunctuation = true
        req.contextualStrings = Edition.dictation + ["Claude", "Slider", "Asana", "Canva", "Reel", "Story", "LinkedIn", "Briefing"]
        request = req
        text = ""; heardSomething = false

        let eng = AVAudioEngine()
        engine = eng
        let input = eng.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else { status = T("Kein Mikrofon gefunden.", "No microphone found."); return }
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt, block: Dictation.tapBlock(req) { [weak self] lvl in
            Task { @MainActor in self?.level = lvl }
        })
        eng.prepare()
        do { try eng.start() } catch { status = T("Mikrofon konnte nicht starten.", "Microphone couldn’t start."); return }
        listening = true
        status = T("Ich höre zu … (bleibt an bis ↩︎ oder Klick aufs Mikrofon)", "Listening … (stays on until ↩︎ or a click on the mic)")
        base = ""
        startTask(rec, req)
    }

    /// Apple beendet eine Erkennung nach Pausen oder ca. 1 Minute – dann einfach nahtlos weiterhören.
    private var base = ""
    private func startTask(_ rec: SFSpeechRecognizer, _ req: SFSpeechAudioBufferRecognitionRequest) {
        task = rec.recognitionTask(with: req, resultHandler: Dictation.resultBlock { [weak self] t, final, failed in
            Task { @MainActor in self?.handle(text: t, final: final, failed: failed) }
        })
    }
    private var restarts: [Date] = []
    private func restartRecognition() {
        guard listening, let rec = recognizer else { return }
        restarts = restarts.filter { Date().timeIntervalSince($0) < 5 } + [Date()]
        if restarts.count > 4 { stop(send: false); status = T("Spracherkennung hat Probleme – nochmal aufs Mikrofon klicken.", "Speech recognition is having trouble – click the mic again."); return }
        base = text.isEmpty ? "" : text + " "
        task?.cancel()
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.addsPunctuation = true
        request = req
        engine?.inputNode.removeTap(onBus: 0)
        if let input = engine?.inputNode {
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0),
                             block: Dictation.tapBlock(req) { [weak self] lvl in Task { @MainActor in self?.level = lvl } })
        }
        startTask(rec, req)
    }

    // Blöcke außerhalb des Main-Actors bauen – sie laufen auf Audio-/Erkennungs-Threads.
    nonisolated private static func tapBlock(_ req: SFSpeechAudioBufferRecognitionRequest,
                                             level: @escaping @Sendable (CGFloat) -> Void) -> AVAudioNodeTapBlock {
        { buf, _ in
            req.append(buf)
            guard let ch = buf.floatChannelData?[0] else { return }
            let n = Int(buf.frameLength); var sum: Float = 0
            for i in stride(from: 0, to: n, by: 8) { sum += abs(ch[i]) }
            level(CGFloat(min(1, sum / Float(max(1, n / 8)) * 12)))
        }
    }
    nonisolated private static func resultBlock(_ cb: @escaping @Sendable (String?, Bool, Bool) -> Void)
        -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { res, err in cb(res?.bestTranscription.formattedString, res?.isFinal ?? false, err != nil) }
    }

    private func handle(text t: String?, final: Bool, failed: Bool) {
        guard listening else { return }
        if let t, !t.isEmpty {
            text = base + t; heardSomething = true
            onText?(text)
        }
        // Kein automatisches Aufhören: bei Ende/Fehler der Erkennung einfach weiterhören.
        if final || failed { restartRecognition() }
    }

    func stop(send: Bool) {
        guard listening else { return }
        listening = false
        silence?.invalidate(); silence = nil
        engine?.stop(); engine?.inputNode.removeTap(onBus: 0); engine = nil
        request?.endAudio(); task?.finish()
        request = nil; task = nil; level = 0
        status = nil
        if send, !text.trimmingCharacters(in: .whitespaces).isEmpty { onFinish?(text) }
        else if !text.isEmpty { onDone?() }
    }
}

// MARK: - Antwort direkt einsetzen

enum Inserter {
    struct Undo { let element: AXUIElement; let old: String }

    /// Ersetzt den markierten Text (Textfeld) durch die Antwort. Sonst: in die Ursprungs-App einfügen (⌘V).
    /// Gibt eine Undo-Info zurück, wenn direkt ersetzt wurde.
    @discardableResult
    static func insert(_ text: String, ctx: CaptureContext) -> Undo? {
        let clean = strip(text)
        if let el = ctx.element, ["AXTextArea", "AXTextField", "AXComboBox"].contains(ctx.role) {
            var settable: DarwinBoolean = false
            let old = AX.string(el, kAXValueAttribute) ?? ""
            if AXUIElementIsAttributeSettable(el, kAXValueAttribute as CFString, &settable) == .success, settable.boolValue,
               AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, clean as CFString) == .success {
                activate(ctx)
                return Undo(element: el, old: old)
            }
        }
        // Allgemeiner Weg: Ursprungs-App nach vorn, ins Nachrichtenfeld fokussieren, einfügen (nicht senden), prüfen.
        let pb = NSPasteboard.general
        let saved = pb.string(forType: .string)
        pb.clearContents(); pb.setString(clean, forType: .string)
        activate(ctx)
        let field = composer(ctx)
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: ctx.bundleID).first?.processIdentifier
        let probe = String(clean.prefix(24))
        var tries = 0
        func step() {
            tries += 1
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == ctx.bundleID
            let simsalaKey = NSApp.windows.contains { $0.isKeyWindow && $0.isVisible }
            guard front, !simsalaKey else {
                if tries < 25 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: step) } else { NSSound.beep() }
                return
            }
            if let field {
                AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                if let pid {
                    let app = AXUIElementCreateApplication(pid)
                    let focused = AX.raw(app, kAXFocusedUIElementAttribute).map { $0 as! AXUIElement }
                    if focused.map({ !CFEqual($0, field) }) ?? true, tries < 25 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: step); return
                    }
                }
            }
            Keys.press(CGKeyCode(kVK_ANSI_V), cmd: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                let landed = field.map { (AX.string($0, kAXValueAttribute) ?? "").contains(probe) } ?? true
                // Nur bei Erfolg die alte Zwischenablage zurück – sonst bleibt dein Text drin (⌘V geht immer).
                if landed, let saved { pb.clearContents(); pb.setString(saved, forType: .string) }
                if !landed { NSSound.beep() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: step)
        return nil
    }

    static func undo(_ u: Undo) {
        AXUIElementSetAttributeValue(u.element, kAXValueAttribute as CFString, u.old as CFString)
    }

    /// Das Feld, in das der Text geht: die markierte Stelle selbst, wenn sie editierbar ist,
    /// sonst das Nachrichtenfeld im selben Fenster („Nachricht an #general“, „Message …“, „Reply …“).
    static func composer(_ ctx: CaptureContext) -> AXUIElement? {
        guard let el = ctx.element else { return nil }
        if ["AXTextArea", "AXTextField", "AXComboBox"].contains(ctx.role) { return el }
        guard let win = AX.raw(el, kAXWindowAttribute).map({ $0 as! AXUIElement }) else { return nil }
        // Vorfahren der markierten Stelle – das Feld mit dem nächsten gemeinsamen Vorfahren gewinnt.
        // So landet eine Antwort auf eine Thread-Nachricht im Thread-Feld, nicht im Channel.
        var chain: [AXUIElement] = []
        var cur: AXUIElement? = el
        while let c = cur, chain.count < 60 { chain.append(c); cur = AX.element(c, kAXParentAttribute) }
        func distance(_ field: AXUIElement) -> Int {
            var p: AXUIElement? = field, up = 0
            while let x = p, up < 60 {
                if let i = chain.firstIndex(where: { CFEqual($0, x) }) { return i * 100 + up }
                p = AX.element(x, kAXParentAttribute); up += 1
            }
            return 99_999
        }
        var best: (AXUIElement, Int)?
        var queue = [win], seen = 0
        while !queue.isEmpty, seen < 6000 {
            let n = queue.removeFirst(); seen += 1
            let r = AX.role(n)
            if r == "AXTextArea" || r == "AXTextField" {
                let d = ((AX.string(n, kAXDescriptionAttribute) ?? "") + " " + (AX.string(n, "AXPlaceholderValue") ?? "") + " " + (AX.string(n, kAXTitleAttribute) ?? "")).lowercased()
                if d.contains("such") || d.contains("search") || d.contains("describe what") || d.contains("find a") || d.contains("adress") || d.contains("address") { continue }
                let looksLikeComposer = ["nachricht", "message", "reply", "antwort", "schreib", "type", "thread"].contains { d.contains($0) } || r == "AXTextArea"
                guard looksLikeComposer else { continue }
                let score = distance(n)
                if best == nil || score < best!.1 { best = (n, score) }
            }
            queue += AX.children(n)
        }
        return best?.0
    }

    /// „In Slack einfügen“ – sagt, wohin der Text geht.
    static func target(_ ctx: CaptureContext) -> String {
        if ["AXTextArea", "AXTextField", "AXComboBox"].contains(ctx.role) { return T("Hier ersetzen", "Replace here") }
        let place = SourceIcon.placeName(pageURL: ctx.pageURL, appName: ctx.appName)
        return place.isEmpty ? T("Einfügen", "Paste") : T("In \(place) einfügen", "Paste into \(place)")
    }

    private static func activate(_ ctx: CaptureContext) {
        NSRunningApplication.runningApplications(withBundleIdentifier: ctx.bundleID).first?.activate()
    }

    /// Entfernt Vorreden wie „Hier ist …:“ und umschließende Anführungszeichen.
    static func strip(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = t.split(separator: "\n", maxSplits: 1).first, first.hasSuffix(":"), first.count < 70,
           t.contains("\n") {
            t = String(t.dropFirst(first.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for (a, b) in [("\"", "\""), ("„", "“"), ("»", "«")] where t.hasPrefix(a) && t.hasSuffix(b) && t.count > 2 {
            t = String(t.dropFirst().dropLast())
        }
        return t
    }
}

enum Keys {
    static func press(_ code: CGKeyCode, cmd: Bool = false) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            if cmd { e?.flags = .maskCommand }
            e?.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Fertige Ergebnisse: Links aus der Antwort als Karten

struct ResultLink: Identifiable {
    let id = UUID()
    let url: URL
    var title: String
    var icon: String

    static func find(in text: String) -> [ResultLink] {
        guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        var seen = Set<String>()
        return det.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
            guard let u = m.url, ["http", "https", "obsidian", "file"].contains(u.scheme ?? ""),
                  seen.insert(u.absoluteString).inserted else { return nil }
            let h = (u.host ?? "").lowercased()
            let (t, i): (String, String) = {
                if h.contains("google") && u.path.contains("/travel/flights") { return (T("Flüge ansehen", "View flights"), "airplane") }
                if (h.contains("google") && u.path.contains("/maps")) || h.contains("maps.app.goo") || h.contains("maps.apple") { return (T("In Maps öffnen", "Open in Maps"), "map.fill") }
                if h.contains("bahn.de") { return (T("Bahn-Verbindung", "Train connection"), "tram.fill") }
                if h.contains("asana") { return (T("Asana-Task öffnen", "Open Asana task"), "checklist") }
                if h.contains("canva") { return (T("Canva-Design öffnen", "Open Canva design"), "paintbrush.fill") }
                if h.contains("notion") { return (T("Notion-Seite öffnen", "Open Notion page"), "doc.richtext") }
                if h.contains("docs.google") { return (T("Google-Doc öffnen", "Open Google Doc"), "doc.text.fill") }
                if h.contains("slack") { return (T("In Slack öffnen", "Open in Slack"), "bubble.left.fill") }
                if u.scheme == "obsidian" { return (T("In Obsidian öffnen", "Open in Obsidian"), "note.text") }
                if u.scheme == "file" { return (T("Datei öffnen", "Open file"), "doc.fill") }
                return (h.replacingOccurrences(of: "www.", with: ""), "link")
            }()
            return ResultLink(url: u, title: t, icon: i)
        }.prefix(4).map { $0 }
    }
}

// MARK: - Als Notiz speichern (Obsidian, sonst Dokumente-Ordner)

enum NoteSaver {
    /// Speichert Auswahl + Gespräch als Markdown. Gibt die URL zum Öffnen zurück.
    static func save(ctx: CaptureContext, transcript: String) -> URL? {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd HH-mm"
        let title = ctx.label.replacingOccurrences(of: "[/:\\\\?*\"<>|#\\[\\]]", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).prefix(50)
        let heading = title.isEmpty ? T("Auswahl", "Selection") : String(title)
        let name = "\(df.string(from: Date())) \(heading).md"
        var md = "---\nquelle: \(ctx.appName)\n"
        if !ctx.pageURL.isEmpty { md += "url: \(ctx.pageURL)\n" }
        md += "erstellt: \(ISO8601DateFormatter().string(from: Date()))\ntags: [simsala]\n---\n\n"
        md += "# \(heading)\n\n"
        if !transcript.isEmpty { md += T("## Gespräch", "## Conversation") + "\n\n\(transcript)\n\n" }
        let excerpt = ctx.text.prefix(3000)
        if !excerpt.isEmpty { md += T("## Ausgewählter Inhalt", "## Selected content") + "\n\n> " + excerpt.replacingOccurrences(of: "\n", with: "\n> ") + "\n" }

        let (dir, vault) = target()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(name)
        guard (try? md.write(to: file, atomically: true, encoding: .utf8)) != nil else { return nil }
        if let vault {
            let rel = file.path.replacingOccurrences(of: vault.path + "/", with: "")
            var c = URLComponents(); c.scheme = "obsidian"; c.host = "open"
            c.queryItems = [URLQueryItem(name: "vault", value: vault.lastPathComponent), URLQueryItem(name: "file", value: rel)]
            return c.url ?? file
        }
        return file
    }

    /// Erster Obsidian-Vault (bevorzugt „Obsidian Vault“), sonst ~/Documents/Simsala Notizen.
    static func target() -> (URL, URL?) {
        let cfg = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/obsidian/obsidian.json")
        if let d = try? Data(contentsOf: cfg), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let vaults = o["vaults"] as? [String: [String: Any]] {
            let paths = vaults.values.compactMap { $0["path"] as? String }
                .filter { FileManager.default.fileExists(atPath: $0 + "/.obsidian") }
            if let p = paths.first(where: { $0.hasSuffix("Obsidian Vault") }) ?? paths.first {
                let v = URL(fileURLWithPath: p)
                return (v.appendingPathComponent("Simsala"), v)
            }
        }
        return (URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(T("Documents/Simsala Notizen", "Documents/Simsala Notes")), nil)
    }
}

// MARK: - Fertige Ergebnisse: Termin oder Aufgabe aus der Auswahl

import EventKit

struct EventDraft: Equatable {
    enum Kind: Equatable { case event, reminder }
    var kind: Kind
    var title: String
    var start: Date
    var end: Date
    var allDay = false
    var hasTime = true
    var location = ""
    var notes = ""
}

enum ResultMaker {
    private static let store = EKEventStore()

    /// Liest Titel, Datum, Uhrzeit, Ort aus der Auswahl (Claude Haiku). Fallback: Datumserkennung von macOS.
    static func extract(_ kind: EventDraft.Kind, ctx: CaptureContext) async -> EventDraft {
        let now = Date()
        let df = DateFormatter(); df.locale = Locale(identifier: T("de_DE", "en_US")); df.dateFormat = "EEEE, yyyy-MM-dd HH:mm"
        let what = kind == .event ? T("einen Kalendertermin", "a calendar event") : T("eine Aufgabe (To-do) mit Fälligkeit", "a task (to-do) with a due date")
        let today = df.string(from: now), tz = TimeZone.current.identifier
        let selection = String(ctx.contextBlock.prefix(2500))
        let prompt = T("""
        Heute ist \(today) (Zeitzone \(tz)).
        Lies aus dieser Auswahl \(what) heraus. Titel kurz und konkret (max. 8 Wörter, in der Sprache der Auswahl).
        Relative Angaben („morgen“, „Freitag“) in echte Daten umrechnen. Ohne Uhrzeit: "time": false.
        Termin ohne Ende: 1 Stunde. Antworte NUR mit JSON:
        {"title":"…","start":"YYYY-MM-DDTHH:MM","end":"YYYY-MM-DDTHH:MM","time":true,"location":"…","notes":"1 Satz Kontext auf Deutsch"}

        AUSWAHL:
        \(selection)
        """, """
        Today is \(today) (time zone \(tz)).
        Extract \(what) from this selection. Title short and concrete (max. 8 words, in the language of the selection).
        Convert relative references ("tomorrow", "Friday") into real dates. No time given: "time": false.
        Event without an end: 1 hour. Reply ONLY with JSON:
        {"title":"…","start":"YYYY-MM-DDTHH:MM","end":"YYYY-MM-DDTHH:MM","time":true,"location":"…","notes":"1 sentence of context in English"}

        SELECTION:
        \(selection)
        """)
        var d = EventDraft(kind: kind, title: String(ctx.label.prefix(60)),
                           start: fallbackDate(ctx.text) ?? nextHour(now), end: now, hasTime: true)
        d.end = d.start.addingTimeInterval(3600)
        if !ctx.pageURL.isEmpty { d.notes = ctx.pageURL }
        if let raw = await QuickComplete.run(prompt, timeout: 8),
           let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
           let o = (try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8))) as? [String: Any] {
            let iso = DateFormatter(); iso.dateFormat = "yyyy-MM-dd'T'HH:mm"; iso.timeZone = .current
            if let t = o["title"] as? String, !t.isEmpty { d.title = t }
            if let s = (o["start"] as? String).flatMap(iso.date) { d.start = s }
            if let e = (o["end"] as? String).flatMap(iso.date), e > d.start { d.end = e } else { d.end = d.start.addingTimeInterval(3600) }
            if let t = o["time"] as? Bool { d.hasTime = t; d.allDay = !t && kind == .event }
            if let l = o["location"] as? String { d.location = l }
            if let n = o["notes"] as? String, !n.isEmpty { d.notes = n + (ctx.pageURL.isEmpty ? "" : "\n\(ctx.pageURL)") }
        }
        return d
    }

    private static func nextHour(_ d: Date) -> Date {
        let c = Calendar.current
        return c.date(bySettingHour: c.component(.hour, from: d) + 1, minute: 0, second: 0, of: d) ?? d
    }
    private static func fallbackDate(_ text: String) -> Date? {
        guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        return det.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.date
    }

    /// Termine: im Google Kalender (über den Connector). Aufgaben: in der Standard-Erinnerungsliste von macOS.
    /// Gibt (Fehler, Link zum Termin) zurück.
    static func save(_ d: EventDraft) async -> (error: String?, link: String?) {
        if d.kind == .event {
            var end = max(d.end, d.start.addingTimeInterval(900))
            if d.allDay { end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: d.start)) ?? end }
            return await GoogleCal.create(title: d.title, start: d.start, end: end, allDay: d.allDay, location: d.location, notes: d.notes)
        }
        return (await saveReminder(d), nil)
    }

    private static func saveReminder(_ d: EventDraft) async -> String? {
        do {
            switch d.kind {
            case .event: return nil
            case .reminder:
                guard try await store.requestFullAccessToReminders() else {
                    return T("Erinnerungen nicht freigegeben – Systemeinstellungen → Datenschutz → Erinnerungen → Simsala.", "Reminders access not granted – System Settings → Privacy & Security → Reminders → Simsala.")
                }
                let r = EKReminder(eventStore: store)
                r.title = d.title
                r.calendar = store.defaultCalendarForNewReminders()
                var comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d.start)
                if !d.hasTime { comps.hour = nil; comps.minute = nil }
                r.dueDateComponents = comps
                if d.hasTime { r.addAlarm(EKAlarm(absoluteDate: d.start)) }
                if !d.notes.isEmpty { r.notes = d.notes }
                try store.save(r, commit: true)
            }
            return nil
        } catch {
            return T("Konnte nicht speichern: ", "Couldn’t save: ") + error.localizedDescription
        }
    }

    static func openApp(_ kind: EventDraft.Kind, link: String? = nil) {
        if kind == .event {   // Termine liegen im Google Kalender, nicht in Apple Kalender
            NSWorkspace.shared.open(URL(string: link ?? "") ?? URL(string: "https://calendar.google.com/calendar/r")!)
            return
        }
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") { NSWorkspace.shared.open(u) }
    }
}

// MARK: - Google Kalender (über den claude.ai-Connector in Claude Code)

/// Vorschlag „Termin finden“: wer, worüber, 3 Slots, in denen beide frei sind.
struct SlotProposal: Equatable {
    struct Slot: Equatable, Hashable { var start: Date; var end: Date }
    var title: String
    var person: String          // Name der anderen Person (leer, wenn unklar)
    var email: String           // für Frei/Belegt und Einladung (leer, wenn nicht gefunden)
    var bothChecked: Bool       // true = Kalender beider Personen geprüft, false = nur meiner
    var slots: [Slot]
    var invite = true           // Einladung an die andere Person schicken
    var meet = true             // Google-Meet-Link anhängen
    var location = ""
}

enum GoogleCal {
    private static let iso: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd'T'HH:mm"; f.timeZone = .current; return f }()

    // MARK: Vorgewärmter Claude-Code-Prozess mit Connectoren
    // Start + Verbinden der claude.ai-Connectoren kostet ~6 s. Ein Prozess wartet schon (stream-json), bevor er gebraucht wird.
    private final class Warm: @unchecked Sendable {
        let p: Process, inW: FileHandle, out: FileHandle, born = Date()
        init(p: Process, inW: FileHandle, out: FileHandle) { self.p = p; self.inW = inW; self.out = out }
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var warm: Warm?

    private static func spawn() -> Warm? {
        guard let path = ClaudeCLI.path else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                       "--no-session-persistence", "--permission-mode", "auto",
                       "--model", QuickComplete.model, "--effort", "low",
                       "--disallowedTools", "Bash,Edit,Write,NotebookEdit,Read,Glob,Grep,WebFetch,WebSearch,Task,Agent",
                       "--append-system-prompt", "Du arbeitest für die Mac-App Simsala. Nutze nur die Werkzeuge, die die Aufgabe braucht, und antworte am Ende ausschließlich mit dem verlangten JSON."]
        p.currentDirectoryURL = URL(fileURLWithPath: NSTemporaryDirectory())
        var env = ProcessInfo.processInfo.environment
        for k in env.keys where k.hasPrefix("CLAUDE_CODE") || k == "CLAUDECODE" { env[k] = nil }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        p.environment = env
        let inP = Pipe(), outP = Pipe()
        p.standardInput = inP; p.standardOutput = outP; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        return Warm(p: p, inW: inP.fileHandleForWriting, out: outP.fileHandleForReading)
    }

    /// Startet schon mal einen Prozess (z. B. sobald „Termin finden“ angeboten wird oder die Slots da sind).
    static func prewarm() {
        lock.lock(); defer { lock.unlock() }
        if let w = warm, w.p.isRunning, Date().timeIntervalSince(w.born) < 240 { return }
        warm?.p.terminate(); warm = spawn()
    }

    private static func take() -> Warm? {
        lock.lock(); defer { lock.unlock() }
        let w = warm; warm = nil
        if let w, w.p.isRunning, Date().timeIntervalSince(w.born) < 240 { return w }
        w?.p.terminate()
        return spawn()
    }

    /// Einmal-Lauf von Claude Code MIT deinen claude.ai-Connectoren (Google Kalender, Gmail, Slack), ohne Datei-/Terminal-Werkzeuge.
    static func run(_ prompt: String, timeout: TimeInterval, fresh: Bool = false) async -> String? {
        guard let w = fresh ? spawn() : take() else { return nil }
        let msg: [String: Any] = ["type": "user", "message": ["role": "user", "content": prompt]]
        guard var line = try? JSONSerialization.data(withJSONObject: msg) else { w.p.terminate(); return nil }
        line.append(0x0A)
        w.inW.write(line)
        return await withTaskGroup(of: String?.self) { g in
            g.addTask {
                await withCheckedContinuation { cont in
                    DispatchQueue.global(qos: .userInitiated).async {
                        var buf = Data(), result: String?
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
                        cont.resume(returning: result)
                    }
                }
            }
            g.addTask { try? await Task.sleep(nanoseconds: UInt64(timeout * 1e9)); return nil }
            let first = await g.next() ?? nil
            w.p.terminate()   // jeder Prozess wird nur einmal benutzt
            g.cancelAll()
            return first
        }
    }

    // MARK: Protokoll für Fehlschläge – damit echte Fälle nachgestellt werden können
    static func log(_ what: String, _ raw: String?) {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Simsala/kalender.log")
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(what): \((raw ?? "<keine Antwort / Zeitüberschreitung>").prefix(1500))\n"
        if let h = try? FileHandle(forWritingTo: url) {
            if (try? h.seekToEnd()) ?? 0 > 300_000 { try? h.truncate(atOffset: 0) }
            h.write(Data(line.utf8)); try? h.close()
        } else {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(line.utf8).write(to: url)
        }
    }

    // MARK: Bekannte Personen (Name → E-Mail), damit die E-Mail nicht jedes Mal gesucht werden muss
    private static var peopleURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Simsala/personen.json")
    }
    static func knownEmail(in text: String) -> (name: String, email: String)? {
        guard let d = try? Data(contentsOf: peopleURL), let m = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return nil }
        let low = text.lowercased()
        return m.filter { low.contains($0.key) }.max { $0.key.count < $1.key.count }.map { ($0.key, $0.value) }
    }
    static func remember(name: String, email: String) {
        let key = name.lowercased().trimmingCharacters(in: .whitespaces)
        guard key.count >= 3, email.contains("@") else { return }
        var m = ((try? Data(contentsOf: peopleURL)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }) ?? [:]
        m[key] = email
        try? FileManager.default.createDirectory(at: peopleURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONSerialization.data(withJSONObject: m, options: [.prettyPrinted, .sortedKeys]).write(to: peopleURL)
    }

    private static func json(_ raw: String?) -> [String: Any]? {
        guard let raw, let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}") else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8))) as? [String: Any]
    }

    /// Wer will den Termin, worüber – und 3 Slots, in denen ich UND die andere Person frei sind (nur lesen, nichts anlegen).
    static func findSlots(ctx: CaptureContext) async -> SlotProposal? {
        let df = DateFormatter(); df.locale = Locale(identifier: "de_DE"); df.dateFormat = "EEEE, yyyy-MM-dd HH:mm"
        let known = knownEmail(in: ctx.contextBlock)
        // Schnell: bekannte Adresse direkt nutzen; sonst Firmenschema prüfen statt Slack/Gmail zu durchsuchen (spart eine ganze Runde).
        let emailHint = known.map { "Ihre E-Mail ist \($0.email) – nicht suchen, direkt verwenden." } ?? """
        Ihre E-Mail: Bei Kolleg:innen probiere DIREKT im selben suggest_time-Aufruf die Adresse nach meinem Firmenschema \
        (z. B. vorname.nachname@meine-domain, Umlaute ä→ae, Leerzeichen im Nachnamen weg) – NICHT vorher in Slack oder Gmail suchen. \
        Nur wenn suggest_time für diese Adresse keinen Kalender kennt oder die Person extern ist: kurz in Gmail/Slack nachsehen. \
        Nichts erfinden; eine Adresse, die nicht bestätigt ist (kein Kalender, kein Treffer), gibst du als "" zurück.
        """
        let prompt = """
        Heute ist \(df.string(from: Date())) (Zeitzone \(TimeZone.current.identifier)).
        In der AUSWAHL unten möchte jemand mit mir einen Termin ausmachen (online oder vor Ort).
        1. Wer ist die andere Person (Absender bzw. Gesprächspartner, nicht ich)? \(emailHint)
        2. Worum soll es gehen? Kurzer Termintitel (max. 6 Wörter, Sprache der Auswahl). Dauer: was genannt ist, sonst 30 Minuten.
        3. Finde mit dem Google Kalender (suggest_time bzw. Frei/Belegt) 3 Slots in den nächsten 7 Werktagen, \
        frühestens in 2 Stunden, Mo–Fr 9–18 Uhr, in denen ich UND die andere Person frei sind. Verteile sie auf verschiedene Tage. \
        Ist ihr Kalender nicht einsehbar, nimm nur meine freien Zeiten und setze "both": false. Wünsche aus dem Text \
        („nächste Woche“, „nachmittags“) beachten.
        NICHTS anlegen, keine Einladung, keine Nachricht schicken – nur lesen.
        Sind die Google-Kalender-Werkzeuge noch nicht da (Connector verbindet noch), such sie mit ToolSearch erneut – gib nicht ohne \
        Kalenderabfrage auf. Ist der Kalender wirklich nicht erreichbar, antworte {"error":"<Grund>"}.
        Antworte NUR mit JSON:
        {"title":"…","person":"Vorname Nachname","email":"…","both":true,"online":true,"location":"","slots":[{"start":"YYYY-MM-DDTHH:MM","end":"YYYY-MM-DDTHH:MM"}]}

        AUSWAHL:
        \(ctx.contextBlock.prefix(2500))
        """
        // Bis zu 2 Versuche: der zweite mit frischem Prozess (falls der erste den Connector nicht rechtzeitig hatte). Nur lesen, also gefahrlos.
        var o: [String: Any] = [:], slots: [SlotProposal.Slot] = []
        for attempt in 1...2 {
            let raw = await run(prompt, timeout: 90, fresh: attempt == 2)
            o = json(raw) ?? [:]
            slots = (o["slots"] as? [[String: Any]] ?? []).compactMap { s -> SlotProposal.Slot? in
                guard let a = (s["start"] as? String).flatMap(iso.date), let b = (s["end"] as? String).flatMap(iso.date), b > a, a > Date() else { return nil }
                return .init(start: a, end: b)
            }
            if !slots.isEmpty { break }
            log("Termin finden, Versuch \(attempt) ohne Slots", raw)
        }
        guard !slots.isEmpty else { return nil }
        let email = (o["email"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        var p = SlotProposal(title: (o["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? T("Austausch", "Catch-up"),
                             person: o["person"] as? String ?? "", email: email.contains("@") ? email : "",
                             bothChecked: o["both"] as? Bool ?? false, slots: Array(slots.prefix(3)))
        p.invite = !p.email.isEmpty
        if !p.email.isEmpty, !p.person.isEmpty, p.bothChecked { remember(name: p.person, email: p.email) }
        p.location = o["location"] as? String ?? ""
        p.meet = (o["online"] as? Bool ?? true) && p.location.isEmpty
        return p
    }

    /// Legt genau einen Termin in meinem primären Google Kalender an. Gibt (Fehler, Link) zurück.
    static func create(title: String, start: Date, end: Date, allDay: Bool = false, location: String = "", notes: String = "",
                       attendee: String = "", meet: Bool = false) async -> (error: String?, link: String?) {
        let day = DateFormatter(); day.dateFormat = "yyyy-MM-dd"; day.timeZone = .current
        var spec: [String: Any] = ["title": title, "timezone": TimeZone.current.identifier,
                                   "start": allDay ? day.string(from: start) : iso.string(from: start),
                                   "end": allDay ? day.string(from: end) : iso.string(from: end), "all_day": allDay]
        if !location.isEmpty { spec["location"] = location }
        if !notes.isEmpty { spec["description"] = notes + T("\n\n– angelegt mit Simsala", "\n\n– created with Simsala") }
        if !attendee.isEmpty { spec["attendees"] = [attendee] }
        if meet { spec["google_meet"] = true }
        let specText = String(data: (try? JSONSerialization.data(withJSONObject: spec, options: [.prettyPrinted, .sortedKeys])) ?? Data(), encoding: .utf8) ?? ""
        let prompt = """
        Lege mit dem Google Kalender (create_event) GENAU EINEN Termin in meinem primären Kalender an – exakt so:
        \(specText)
        \(attendee.isEmpty ? "Keine Teilnehmer einladen." : "Lade \(attendee) als Teilnehmer ein und verschick die Einladung (sendUpdates: all).")
        \(meet ? "Hänge einen Google-Meet-Link an." : "Keinen Meet-Link.")
        Ändere nichts anderes, lege nichts doppelt an.
        Antworte NUR mit JSON: {"ok":true,"link":"<htmlLink des Termins>"} oder {"ok":false,"error":"…"}
        """
        // Kein automatischer zweiter Versuch: könnte einen doppelten Termin samt Einladung anlegen.
        let raw = await run(prompt, timeout: 75)
        if json(raw)?["ok"] as? Bool != true { log("Termin anlegen fehlgeschlagen", raw) }
        guard let o = json(raw) else {
            return (T("Google Kalender nicht erreichbar – ist der Connector in Claude Code verbunden (claude mcp list)?",
                      "Google Calendar not reachable – is the connector connected in Claude Code (claude mcp list)?"), nil)
        }
        if o["ok"] as? Bool == true { return (nil, o["link"] as? String) }
        return (T("Google Kalender: ", "Google Calendar: ") + (o["error"] as? String ?? T("unbekannter Fehler", "unknown error")), nil)
    }
}


// MARK: - Logo der Quelle (Slack, Notion, … oder blauer Globus)

/// Ein Logo pro Quelle. Die Liste steht nur in logos/logos.tsv (eine Quelle der Wahrheit).
enum SourceIcon {
    private static let rules: [(key: String, host: String, path: String)] = {
        guard let url = Bundle.main.url(forResource: "logos", withExtension: "tsv", subdirectory: "Logos"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").flatMap { line -> [(String, String, String)] in
            let cols = line.split(separator: "\t").map(String.init)
            guard cols.count == 3, !line.hasPrefix("#") else { return [] }
            return cols[2].split(separator: ",").map { p in
                let parts = p.split(separator: "/", maxSplits: 1).map(String.init)
                return (cols[0], parts[0], parts.count > 1 ? "/" + parts[1] : "")
            }
        }
    }()
    private static var cache: [String: NSImage] = [:]

    /// Welches Logo passt zu dieser Adresse? Bei mehreren Treffern gewinnt der genaueste.
    static func key(for pageURL: String) -> String? {
        guard let u = URL(string: pageURL), let host = u.host?.lowercased() else { return nil }
        let path = u.path.lowercased()
        return rules
            .filter { (host == $0.host || host.hasSuffix("." + $0.host)) && path.hasPrefix($0.path) }
            .max { ($0.host.count + $0.path.count) < ($1.host.count + $1.path.count) }?.key
    }

    /// Web: bekanntes Logo oder blauer Globus. App: das App-Icon.
    static func image(pageURL: String, appIcon: NSImage?) -> NSImage? {
        guard !pageURL.isEmpty else { return appIcon }
        let k = key(for: pageURL) ?? "globe"
        if let i = cache[k] { return i }
        var img: NSImage?
        if k == "globe" {
            let cfg = NSImage.SymbolConfiguration(pointSize: 30, weight: .regular)
                .applying(.init(paletteColors: [.systemBlue]))
            img = NSImage(systemSymbolName: "globe", accessibilityDescription: "Website")?.withSymbolConfiguration(cfg)
        } else if let url = Bundle.main.url(forResource: k, withExtension: "png", subdirectory: "Logos") {
            img = NSImage(contentsOf: url)
        }
        cache[k] = img
        return img ?? appIcon
    }
}

// MARK: - Simsala-Brain: lernt still, welche Schnellfunktion du wo nimmst

/// Zählt pro Ort (Slack, Notion, eine Website, eine App) und Aktion. Ältere Nutzung verblasst (Halbwertszeit 30 Tage).
/// Liegt nur lokal in ~/Library/Application Support/Simsala/brain.json.
@MainActor
enum Brain {
    struct Entry: Codable { var title: String; var count: Double; var last: Date }
    private static let file: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Simsala")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("brain.json")
    }()
    // Die Datei kann sich von außen ändern (Abgleich mit dem anderen Mac) – vor jedem Lesen/Schreiben neu laden, wenn sie neuer ist.
    private static var loadedAt: Date?
    private static var cache: [String: [String: Entry]] = [:]
    private static var data: [String: [String: Entry]] {
        get {
            let m = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date
            if loadedAt == nil || (m != nil && m! > loadedAt!) {
                cache = (try? JSONDecoder().decode([String: [String: Entry]].self, from: Data(contentsOf: file))) ?? cache
                loadedAt = m ?? Date()
            }
            return cache
        }
        set {
            cache = newValue
            try? JSONEncoder().encode(newValue).write(to: file, options: .atomic)
            loadedAt = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date ?? Date()
        }
    }

    /// Ort: bekanntes Tool (slack, notion …), sonst Website-Host, sonst die App.
    static func place(_ ctx: CaptureContext) -> String {
        if let k = SourceIcon.key(for: ctx.pageURL) { return k }
        if let h = URL(string: ctx.pageURL)?.host { return h.replacingOccurrences(of: "www.", with: "") }
        return ctx.appName.isEmpty ? ctx.bundleID : ctx.appName
    }

    static func record(_ a: QuickAction, ctx: CaptureContext) {
        let p = place(ctx)
        var e = data[p]?[a.id] ?? Entry(title: a.title, count: 0, last: .now)
        e.count = weight(e) + 1; e.last = .now; e.title = a.title
        data[p, default: [:]][a.id] = e
    }

    /// Eigene Eingaben lernen (nur Ausgaben mit LEARN_TYPING), auch Nachfragen im Chat: Tippst du in derselben Situation dreimal dasselbe,
    /// wird es zum Schnellvorschlag. Gespeichert unter „*“, Situation im Schlüssel.
    static func recordTyped(_ q: String, ctx: CaptureContext) {
        #if LEARN_TYPING
        let norm = normalize(q)
        guard norm.count >= 6, norm.count <= 400 else { return }
        let sit = Situations.detect(ctx.signals)?.id ?? "frei"
        guard sit != "sensitive" else { return }
        let id = "typed:\(sit):\(norm)"
        var e = data["*"]?[id] ?? Entry(title: q, count: 0, last: .now)
        e.count = weight(e) + 1; e.last = .now; e.title = q.trimmingCharacters(in: .whitespacesAndNewlines)
        data["*", default: [:]][id] = e
        #endif
    }
    static func normalize(_ q: String) -> String {
        q.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty && $0 != "bitte" }.joined(separator: " ")
    }
    /// Gelernte Eingaben für diese Situation als Vorschläge (ab 3 Mal).
    static func typedActions(_ signals: ContextSignals) -> [QuickAction] {
        let sit = Situations.detect(signals)?.id ?? "frei"
        return (data["*"] ?? [:]).filter { $0.key.hasPrefix("typed:\(sit):") && weight($0.value) >= 2.5 }
            .sorted { weight($0.value) > weight($1.value) }.prefix(2)
            .map { QuickAction(id: $0.key, title: shortTitle($0.value.title), icon: "text.cursor", prompt: $0.value.title) }
    }
    static func shortTitle(_ q: String) -> String {
        let words = q.split(separator: " ").prefix(4).joined(separator: " ")
        return words.count > 22 ? String(words.prefix(21)) + "…" : words
    }

    private static func weight(_ e: Entry) -> Double {
        e.count * pow(0.5, Date().timeIntervalSince(e.last) / (30 * 86400))
    }

    /// Deine Favoriten an diesem Ort nach vorn; einer, der fehlt, ersetzt den schwächsten Vorschlag.
    static func personalize(_ list: [QuickAction], ctx: CaptureContext, signals: ContextSignals) -> [QuickAction] {
        let typed = typedActions(signals)
        var mine = data[place(ctx)] ?? [:]
        for t in typed { mine[t.id] = data["*"]?[t.id] }
        guard !mine.isEmpty, !list.isEmpty else { return Catalog.withMustSkill(list, signals, limit: max(3, list.count)) }
        let score = { (id: String) in mine[id].map(weight) ?? 0 }
        var out = list
        let pool = typed + Catalog.candidates(signals) + Catalog.all.map(\.action).filter { !$0.isSkill || Catalog.installedNames.contains(String($0.id.dropFirst(6))) }
            + CustomActions.all.map(CustomActions.quick)
        for (id, _) in mine.filter({ weight($0.value) >= 2 }).sorted(by: { weight($0.value) > weight($1.value) }).prefix(2)
        where !out.contains(where: { $0.id == id }) {
            guard let a = pool.first(where: { $0.id == id }),
                  let weakest = out.indices.min(by: { (score(out[$0].id), -$0) < (score(out[$1].id), -$1) }),
                  score(out[weakest].id) < score(id) else { continue }
            out[weakest] = a
        }
        let sorted = out.enumerated().sorted { (score($0.element.id), -Double($0.offset)) > (score($1.element.id), -Double($1.offset)) }.map(\.element)
        return Catalog.withMustSkill(sorted, signals, limit: max(3, sorted.count))
    }

    /// Für die Einstellungen: was Simsala über dich gelernt hat.
    static func summary(limit: Int = 6) -> [String] {
        data.flatMap { p, acts in acts.map { (p, $0.value) } }
            .filter { weight($0.1) >= 1 }
            .sorted { weight($0.1) > weight($1.1) }
            .prefix(limit)
            .map { T("\($0.0 == "*" ? "Getippt" : SourceIcon.prettyPlace($0.0)): „\($0.1.title.prefix(40))“ · \(Int($0.1.count.rounded()))×", "\(SourceIcon.prettyPlace($0.0)): “\($0.1.title)” · \(Int($0.1.count.rounded()))×") }
    }

    static func forget() { data = [:]; try? FileManager.default.removeItem(at: file) }
}

extension SourceIcon {
    /// „Slack“, „YouTube“, „spiegel.de“ oder der App-Name.
    static func placeName(pageURL: String, appName: String) -> String {
        if let k = key(for: pageURL) { return prettyPlace(k) }
        if let h = URL(string: pageURL)?.host { return h.replacingOccurrences(of: "www.", with: "") }
        return appName
    }
    /// „Maras Slack-Nachricht“ neben fettem „Slack“ → „Maras Nachricht“ (kein Wort doppelt).
    static func withoutPlace(_ label: String, place: String) -> String {
        guard !place.isEmpty else { return label }
        var s = label
        for v in [place + "-", place + " · ", " · " + place, place + " "] { s = s.replacingOccurrences(of: v, with: "", options: .caseInsensitive) }
        s = s.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s.caseInsensitiveCompare(place) != .orderedSame else { return label }
        return s.prefix(1).uppercased() + s.dropFirst()
    }
    static func prettyPlace(_ p: String) -> String {
        let names = ["gsheets": "Google Sheets", "gslides": "Google Slides", "gdocs": "Google Docs", "gmail": "Gmail",
                     "gcal": T("Google Kalender", "Google Calendar"), "gdrive": "Google Drive", "gmeet": "Google Meet", "gnews": "Google News",
                     "x": "X", "chatgpt": "ChatGPT", "linkedin": "LinkedIn", "youtube": "YouTube",
                     "tiktok": "TikTok", "whatsapp": "WhatsApp", "github": "GitHub", "hubspot": "HubSpot", "clickup": "ClickUp"]
        return names[p] ?? (p.contains(".") ? p : p.prefix(1).uppercased() + p.dropFirst())
    }
}

extension Inserter {
    /// Lässt sich der ausgewählte Text direkt ersetzen (eigener Entwurf in Slack, Word, Mail …)?
    static func canReplace(_ ctx: CaptureContext) -> Bool {
        guard let el = ctx.element, ["AXTextArea", "AXTextField", "AXComboBox"].contains(ctx.role) else { return false }
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(el, kAXValueAttribute as CFString, &settable) == .success && settable.boolValue
    }
}


// MARK: - Simsala-Mauszeiger

enum SimsalaCursor {
    /// macOS-Pfeil, Spitze bei `tip` (= Mausposition), etwas größer als der Systempfeil, damit er ihn verdeckt.
    private static func arrow(_ tip: NSPoint, h: CGFloat = 25) -> NSBezierPath {
        let s = h / 22
        let pts: [(CGFloat, CGFloat)] = [(0, 0), (0, -17), (4.2, -13.2), (7, -19.6), (9.6, -18.5), (6.9, -12.3), (12.4, -12.3)]
        let p = NSBezierPath()
        for (i, (x, y)) in pts.enumerated() {
            let q = NSPoint(x: tip.x + x * s, y: tip.y + y * s)
            i == 0 ? p.move(to: q) : p.line(to: q)
        }
        p.close(); p.lineJoinStyle = .round
        return p
    }

    static func draw(tip: NSPoint, time: TimeInterval) {
        let a = arrow(tip)
        let light = NSColor(srgbRed: 1.0, green: 0.66, blue: 0.45, alpha: 1)
        let deep = NSColor(srgbRed: 0.70, green: 0.30, blue: 0.17, alpha: 1)
        // zwei Schein-Schichten, gegenläufig atmend (Periode 1,8 s)
        for (color, base, amp, shift) in [(deep, 14.0, 7.0, 0.0), (light, 6.0, 5.0, 0.5)] {
            let w = CGFloat(0.5 + 0.5 * sin((time / 1.8 + shift) * 2 * .pi))
            NSGraphicsContext.saveGraphicsState()
            let sh = NSShadow(); sh.shadowOffset = .zero
            sh.shadowColor = color.withAlphaComponent(0.5 + 0.35 * w); sh.shadowBlurRadius = CGFloat(base) + CGFloat(amp) * w
            sh.set(); claudeOrange.setFill(); a.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        claudeOrange.setFill(); a.fill()                       // ein Orange, kein Verlauf
        NSColor.white.setStroke(); a.lineWidth = 1.5; a.stroke()
        // Namensschild „Simsala“ unter dem Pfeil – 1 s sichtbar, dann weich weg
        let alpha = CGFloat(max(0, min(1, (1.4 - time) / 0.4)))
        guard alpha > 0 else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                                                    .foregroundColor: NSColor.white.withAlphaComponent(alpha)]
        let ts = ("Simsala" as NSString).size(withAttributes: attrs)
        let r = NSRect(x: tip.x + 10, y: tip.y - 28 - ts.height, width: ts.width + 16, height: ts.height + 6)
        claudeOrange.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        ("Simsala" as NSString).draw(at: NSPoint(x: r.minX + 8, y: r.minY + 3), withAttributes: attrs)
    }

    /// Systempfeil ausblenden, solange Simsala aktiv ist (geht auch, wenn eine andere App vorne ist).
    private static var hidden = false
    static func hideSystemCursor(_ hide: Bool) {
        guard hide != hidden else { return }
        typealias Conn = @convention(c) () -> Int32
        typealias SetProp = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        if hide, let h = dlopen(nil, RTLD_NOW), let c = dlsym(h, "_CGSDefaultConnection"), let sp = dlsym(h, "CGSSetConnectionProperty") {
            let cid = unsafeBitCast(c, to: Conn.self)()
            _ = unsafeBitCast(sp, to: SetProp.self)(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        }
        hidden = hide
        if hide { CGDisplayHideCursor(CGMainDisplayID()) } else { CGDisplayShowCursor(CGMainDisplayID()) }
    }
}


/// Die letzten 30 Auswahlen (nur auf diesem Mac): ~/Library/Application Support/Simsala/verlauf.jsonl.
/// Im Format von `--route-test`, damit sich echte Fälle nachstellen lassen. Sensible Auswahlen werden nie gespeichert.
enum Verlauf {
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Simsala/verlauf.jsonl")
    static func merken(ctx: CaptureContext, signals s: ContextSignals, chips: [QuickAction]) {
        guard let d = eintrag(ctx: ctx, signals: s, chips: chips),
              let j = try? JSONSerialization.data(withJSONObject: d), let line = String(data: j, encoding: .utf8) else { return }
        var lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        lines.append(line)
        try? (lines.suffix(30).joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
    /// Ein Eintrag im Format von `--route-test`; nil bei sensiblen Auswahlen.
    static func eintrag(ctx: CaptureContext, signals s: ContextSignals, chips: [QuickAction]) -> [String: Any]? {
        let sit = Situations.detect(s)
        guard sit?.sensitive != true else { return nil }
        return ["id": ISO8601DateFormatter().string(from: .now), "app": ctx.appName, "bundle": ctx.bundleID,
                                "host": s.host, "url": s.url, "role": s.role, "text": String(s.text.prefix(600)), "ocr": String(s.ocr.prefix(400)),
                                "link": s.link, "title": s.title, "label": String(s.label.prefix(300)), "labels": s.labels,
                                "region": s.isRegion, "situation": sit?.id ?? "", "news": s.newsKind ?? "", "chips": chips.map(\.id)]
    }
}

/// Daumen hoch/runter im Pop-up: sichert den Fall dauerhaft (nur auf diesem Mac), samt Vorschlägen, Chat, Urteil und
/// Kommentar, in ~/Library/Application Support/Simsala/feedback.jsonl (höchstens 500). Sensible Auswahlen nie.
enum Feedback {
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Simsala/feedback.jsonl")
    @discardableResult
    static func merken(id: String, urteil: String, kommentar: String, ctx: CaptureContext, chips: [QuickAction], msgs: [(String, String)]) -> Bool {
        guard var d = Verlauf.eintrag(ctx: ctx, signals: ctx.signals, chips: chips) else { return false }
        d["id"] = id
        d["urteil"] = urteil
        d["kommentar"] = String(kommentar.prefix(2000))
        d["gemeldet"] = ISO8601DateFormatter().string(from: .now)
        d["chipTitel"] = chips.map(\.title)
        d["chat"] = msgs.filter { $0.0 == "user" || $0.0 == "assistant" }.map { ["rolle": $0.0, "text": String($0.1.prefix(1500))] }
        guard let j = try? JSONSerialization.data(withJSONObject: d), let line = String(data: j, encoding: .utf8) else { return false }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
            .filter { !$0.contains("\"id\":\"\(id)\"") }
        lines.append(line)
        return (try? (lines.suffix(500).joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)) != nil
    }
}


/// Pop-up-Chats für das nächtliche Lernen (nur Ausgaben mit LEARN_TYPING, nur auf diesem Mac):
/// ~/Library/Application Support/Simsala/chats.jsonl, die letzten 200 Chats, nie sensible Auswahlen.
@MainActor
enum ChatArchiv {
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Simsala/chats.jsonl")
    static func merken(id: String, ctx: CaptureContext, msgs: [(String, String)]) {
        #if LEARN_TYPING
        let sig = ctx.signals
        let sit = Situations.detect(sig)
        guard sit?.sensitive != true, msgs.contains(where: { $0.0 == "user" }) else { return }
        let d: [String: Any] = ["id": id, "zeit": ISO8601DateFormatter().string(from: .now), "ort": Brain.place(ctx),
                                "situation": sit?.id ?? "", "auswahl": String(sig.subject.prefix(500)),
                                "verlauf": msgs.filter { $0.0 == "user" || $0.0 == "assistant" }.map { ["rolle": $0.0, "text": String($0.1.prefix(1500))] }]
        guard let j = try? JSONSerialization.data(withJSONObject: d), let line = String(data: j, encoding: .utf8) else { return }
        var lines = ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
            .filter { !$0.contains("\"id\":\"\(id)\"") }
        lines.append(line)
        try? (lines.suffix(200).joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        #endif
    }
}
