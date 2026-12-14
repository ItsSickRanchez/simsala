// Simsala — zeig auf etwas auf deinem Bildschirm und frag Claude dazu.
// Shortcut: ⌃⌥ Leertaste  →  Element anklicken (oder Bereich ziehen)  →  Pop-up-Chat.

import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox
import ApplicationServices
import ScreenCaptureKit
import Security
import ServiceManagement

let claudeOrange = NSColor(red: 0.851, green: 0.467, blue: 0.341, alpha: 1)
let claudeOrangeUI = Color(nsColor: claudeOrange)

// MARK: - Settings & Keychain

enum Keychain {
    static let service = Edition.keychain
    static let account = "anthropic-api-key"

    static func get() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}

enum Settings {
    static let models: [(id: String, name: String)] = [
        ("claude-opus-5-5", T("Claude Opus 5.5 (klügste)", "Claude Opus 5.5 (smartest)")),
        ("claude-sonnet-5-5", T("Claude Sonnet 5.5 (schneller)", "Claude Sonnet 5.5 (faster)")),
        ("claude-haiku-5-5", T("Claude Haiku 5.5 (am schnellsten)", "Claude Haiku 5.5 (fastest)")),
    ]
    static let fallbackModels: Set<String> = ["claude-opus-5-5", "claude-sonnet-5-5"]

    static var model: String {
        get { UserDefaults.standard.string(forKey: "model") ?? "claude-opus-5-5" }
        set { UserDefaults.standard.set(newValue, forKey: "model") }
    }
    static var effort: String {
        get { UserDefaults.standard.string(forKey: "effort") ?? "low" }
        set { UserDefaults.standard.set(newValue, forKey: "effort") }
    }
    static var overlayStyle: String {
        get { "glow" }   // nur noch ein Stil: leichtes Orange
        set { UserDefaults.standard.set(newValue, forKey: "overlayStyle") }
    }
    static var apiKey: String? {
        if let k = Keychain.get(), !k.isEmpty { return k }
        if let k = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !k.isEmpty { return k }
        return nil
    }
}

// MARK: - Global hotkey (Carbon, braucht keine Berechtigung)

final class HotKey {
    private static var ref: EventHotKeyRef?
    private static var action: (() -> Void)?
    private static var installed = false

    /// Registriert (oder ersetzt) den globalen Shortcut. Gibt false zurück, wenn macOS ihn ablehnt.
    @discardableResult
    static func register(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        HotKey.action = action
        if !installed {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { HotKey.action?() }
                return noErr
            }, 1, &spec, nil, nil)
            installed = true
        }
        unregister()
        let id = EventHotKeyID(signature: OSType(0x434C5054), id: 1) // "CLPT"
        return RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr
    }

    static func unregister() {
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
    }
}

/// Der vom Nutzer gewählte Shortcut (Standard: ⌃⌥ Leertaste).
struct Shortcut {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon-Modifier
    var key: String         // Anzeigename der Taste

    static let changed = Notification.Name("ShortcutChanged")
    static let standard = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), key: "Leertaste")

    static var current: Shortcut {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: "hkCode") != nil else { return standard }
            return Shortcut(keyCode: UInt32(d.integer(forKey: "hkCode")), modifiers: UInt32(d.integer(forKey: "hkMods")),
                            key: d.string(forKey: "hkKey") ?? "?")
        }
        set {
            let d = UserDefaults.standard
            d.set(Int(newValue.keyCode), forKey: "hkCode"); d.set(Int(newValue.modifiers), forKey: "hkMods")
            d.set(newValue.key, forKey: "hkKey")
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃ " }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥ " }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧ " }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘ " }
        return s + (key == "Leertaste" ? T("Leertaste", "Space") : key)
    }

    static func from(_ e: NSEvent) -> Shortcut? {
        let f = e.modifierFlags
        var m: UInt32 = 0
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        if f.contains(.command) { m |= UInt32(cmdKey) }
        let names: [Int: String] = [kVK_Space: "Leertaste", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
            kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        let code = Int(e.keyCode)
        let isF = (names[code] ?? "").hasPrefix("F")
        // Ohne ⌃/⌥/⌘ nur Funktionstasten erlauben – sonst blockiert der Shortcut normales Tippen.
        guard m & UInt32(controlKey | optionKey | cmdKey) != 0 || isF else { return nil }
        let key = names[code] ?? (e.charactersIgnoringModifiers ?? "?").uppercased()
        return Shortcut(keyCode: UInt32(code), modifiers: m, key: key)
    }
}

// MARK: - Accessibility helpers

enum AX {
    static let systemWide: AXUIElement = {
        let s = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(s, 0.3)
        return s
    }()

    static func raw(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
    }
    static func string(_ el: AXUIElement, _ attr: String) -> String? { raw(el, attr) as? String }
    static func element(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
        guard let v = raw(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    static func children(_ el: AXUIElement) -> [AXUIElement] {
        guard let v = raw(el, kAXChildrenAttribute) else { return [] }
        return (v as? [AXUIElement]) ?? []
    }
    static func role(_ el: AXUIElement) -> String { string(el, kAXRoleAttribute) ?? "" }
    static func pid(_ el: AXUIElement) -> pid_t { var p: pid_t = 0; AXUIElementGetPid(el, &p); return p }

    /// Frame in globalen Bildschirmkoordinaten (Ursprung oben links am Hauptbildschirm).
    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let p = raw(el, kAXPositionAttribute), let s = raw(el, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt)
        AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }

    static func hit(_ p: CGPoint) -> AXUIElement? {
        var el: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(p.x), Float(p.y), &el) == .success else { return nil }
        return el
    }

    /// Chrome, Slack, Notion & Co. (Chromium/Electron) zeigen den Inhalt ihrer Webseiten nur, wenn man
    /// danach fragt – so wie es VoiceOver tut. Danach ist das DOM als Element-Baum lesbar
    /// (Texte, Links, HTML-id/-Klassen), ähnlich wie bei „Element untersuchen“.
    private static var webEnabled = Set<pid_t>()
    static func enableWeb(_ pid: pid_t) {
        guard pid > 0, !webEnabled.contains(pid) else { return }
        webEnabled.insert(pid)
        let app = AXUIElementCreateApplication(pid)
        if AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) != .success {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    static func url(_ el: AXUIElement) -> String? {
        guard let v = raw(el, "AXURL") else { return nil }
        if CFGetTypeID(v) == CFURLGetTypeID() { return (v as! URL).absoluteString }
        return v as? String
    }

    /// Enger Rahmen um den tatsächlichen Inhalt (Texte, Bilder, Buttons) statt um das ganze Feld.
    static func contentBounds(_ el: AXUIElement, frame: CGRect) -> CGRect {
        var union: CGRect?
        var queue: [(AXUIElement, Int)] = [(el, 0)]
        var visited = 0
        let leafRoles: Set<String> = ["AXStaticText", "AXImage", "AXButton", "AXLink", "AXTextField", "AXTextArea",
                                      "AXCheckBox", "AXPopUpButton", "AXHeading", "AXCell"]
        while !queue.isEmpty, visited < 160 {
            let (e, d) = queue.removeFirst(); visited += 1
            let kids = d < 9 ? children(e) : []
            let r = role(e)
            let hasText = !(string(e, kAXValueAttribute) ?? string(e, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            if (kids.isEmpty && (hasText || leafRoles.contains(r))) || r == "AXImage" {
                if let f = AX.frame(e), f.width > 1, f.height > 1 {
                    let c = f.intersection(frame)
                    if !c.isNull { union = union.map { $0.union(c) } ?? c }
                }
                if r == "AXImage" { continue }
            }
            for k in kids { queue.append((k, d + 1)) }
        }
        guard let u = union, u.width * u.height < frame.width * frame.height * 0.92 else { return frame }
        return u.insetBy(dx: -5, dy: -4).intersection(frame.insetBy(dx: -2, dy: -2))
    }

    /// Nur die Textzeilen (und Bilder) – ohne Leerraum, Knöpfe und Reaktionen drumherum.
    static func textBounds(_ el: AXUIElement, frame: CGRect) -> CGRect {
        var union: CGRect?, images: CGRect?
        var queue: [(AXUIElement, Int)] = [(el, 0)]
        var visited = 0
        while !queue.isEmpty, visited < 220 {
            let (e, d) = queue.removeFirst(); visited += 1
            let r = role(e)
            if r == "AXButton" || r == "AXPopUpButton" || r == "AXToolbar" || r == "AXMenuButton" { continue }   // Reaktionen, Aktionsleiste
            let kids = d < 10 ? children(e) : []
            let txt = (string(e, kAXValueAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if (r == "AXStaticText" && !txt.isEmpty) || r == "AXImage" || r == "AXTextArea" || r == "AXTextField" {
                if let f = AX.frame(e), f.width > 1, f.height > 1 {
                    let c = f.intersection(frame)
                    if !c.isNull {
                        if r == "AXImage" { images = images.map { $0.union(c) } ?? c }   // Avatar & Co. nur, wenn kein Text da ist
                        else { union = union.map { $0.union(c) } ?? c }
                    }
                }
                if r != "AXStaticText" { continue }
            }
            for k in kids { queue.append((k, d + 1)) }
        }
        guard let u = union ?? images else { return contentBounds(el, frame: frame) }
        return u.insetBy(dx: -6, dy: -4).intersection(frame.insetBy(dx: -2, dy: -2))
    }

    static func pageURL(_ el: AXUIElement) -> String? {
        var cur: AXUIElement? = el; var d = 0
        while let e = cur, d < 60 {
            if role(e) == "AXWebArea" { return url(e) }
            cur = element(e, kAXParentAttribute); d += 1
        }
        return nil
    }

    /// Webseiten-Infos zu einem Element: Seite (Titel + URL), Link-Ziel, HTML-id und -Klassen.
    static func webDetails(_ el: AXUIElement) -> [String] {
        var out: [String] = []
        var link: String?
        var cur: AXUIElement? = el
        var depth = 0
        while let e = cur, depth < 60 {
            let r = role(e)
            if link == nil, r == "AXLink", let u = url(e) { link = u }
            if r == "AXWebArea" {
                let title = string(e, kAXTitleAttribute) ?? ""
                if let u = url(e) { out.insert("Webseite: \(title.isEmpty ? "" : title + " – ")\(u)", at: 0) }
                break
            }
            cur = element(e, kAXParentAttribute); depth += 1
        }
        guard !out.isEmpty else { return [] }   // kein Web-Inhalt
        if let link { out.append("Link-Ziel: \(link)") }
        var html: [String] = []
        if let id = string(el, "AXDOMIdentifier"), !id.isEmpty { html.append("#\(id)") }
        if let cls = raw(el, "AXDOMClassList") as? [String], !cls.isEmpty {
            html.append(cls.prefix(6).map { "." + $0 }.joined())
        }
        if !html.isEmpty { out.append("HTML-Element: \(html.joined(separator: " "))") }
        return out
    }

    static func label(_ el: AXUIElement) -> String? {
        for a in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
            if let s = string(el, a)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        }
        return nil
    }

    /// Liest sichtbaren Text aus einem Element-Baum. `within` beschränkt auf einen Bereich.
    static func collectText(_ root: AXUIElement, within: CGRect? = nil, maxChars: Int = 8000, maxNodes: Int = 6000) -> String {
        var lines: [String] = []
        var seen = Set<String>()
        var visited = 0, total = 0
        func visit(_ el: AXUIElement, depth: Int) {
            if visited > maxNodes || total > maxChars || depth > 90 { return }
            visited += 1
            let role = role(el)
            if role == kAXMenuBarRole || role == kAXMenuRole { return }
            if let r = within, let f = frame(el), f.width > 0, f.height > 0, !f.intersects(r) { return }
            for a in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute] {
                guard let s = string(el, a)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !s.isEmpty, !seen.contains(s) else { continue }
                seen.insert(s)
                let clipped = String(s.prefix(4000))
                lines.append(clipped)
                total += clipped.count
            }
            for c in children(el) { visit(c, depth: depth + 1) }
        }
        visit(root, depth: 0)
        return String(lines.joined(separator: "\n").prefix(maxChars))
    }
}

// MARK: - Selection

struct Selection {
    enum Kind { case element, region }
    var kind: Kind
    var rect: CGRect            // global, Ursprung oben links
    var element: AXUIElement?
    var extra: [AXUIElement] = []   // Mehrfachauswahl (Leertaste gehalten)
    var thumbs: [CGImage] = []      // Miniaturen der Mehrfachauswahl (fürs Pop-up)
}

/// Ein gesammeltes Element der Mehrfachauswahl (mit Zeitpunkt für die Animation).
struct MultiItem {
    let el: AXUIElement
    let rect: CGRect
    let added = Date()
    var thumb: CGImage?
}

/// Kleine Animationskurven fürs Overlay.
enum Anim {
    /// 0 → 1 mit leichtem Überschwingen (Feder).
    static func spring(_ x: Double) -> CGFloat {
        let x = max(0, min(1, x)); return x >= 1 ? 1 : CGFloat(1 - exp(-5 * x) * cos(9 * x))
    }
    static func easeInOut(_ x: Double) -> CGFloat {
        let x = max(0, min(1, x)); return CGFloat(x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2)
    }
}

func cgToCocoa(_ r: CGRect) -> NSRect {
    let primaryH = NSScreen.screens.first?.frame.height ?? 0
    return NSRect(x: r.minX, y: primaryH - r.maxY, width: r.width, height: r.height)
}

// MARK: - Pointer mode (Overlay + Event-Tap)

final class OverlayView: NSView {
    weak var controller: PointerController?
    private var shown: CGRect?          // animierte Box (gleitet zur Ziel-Box)
    private var timer: Timer?
    private let born = Date()

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        guard window != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
    }
    override func removeFromSuperview() { timer?.invalidate(); super.removeFromSuperview() }

    private func tick() {
        guard let c = controller, let w = window, w.isVisible, c.active else { timer?.invalidate(); timer = nil; return }
        let target = c.dragRect ?? c.hoverRect
        if let t = target {
            shown = t   // ohne Zieh-Animation: der Rahmen steht sofort richtig
        } else { shown = nil }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = controller, let win = window else { return }
        func local(_ r: CGRect) -> NSRect { cgToCocoa(r).offsetBy(dx: -win.frame.minX, dy: -win.frame.minY) }

        let style = c.dragRect != nil ? "glow" : Settings.overlayStyle
        // bereits gesammelte Elemente (Leertaste): Rahmen ploppt mit Nummer, Miniatur fliegt in die Leiste
        let now = Date()
        let mouseHere = win.frame.contains(NSEvent.mouseLocation)
        let tray = mouseHere && !c.multi.isEmpty ? trayRect(count: c.multi.count) : nil
        for (n, m) in c.multi.enumerated() {
            let t = now.timeIntervalSince(m.added)
            let lr = local(m.rect)
            let grow = 1 + 0.14 * (1 - Anim.spring(t / 0.42))
            let r = lr.insetBy(dx: -lr.width * (grow - 1) / 2, dy: -lr.height * (grow - 1) / 2)
            withAlpha(CGFloat(min(1, t / 0.12))) { OverlayStyle.draw("glow", rect: r, bounds: bounds, onThisScreen: true) }
            drawBadge("\(n + 1)", at: NSPoint(x: lr.maxX + 4, y: lr.maxY - 8), scale: Anim.spring(max(0, t - 0.06) / 0.4))
            if let tray, t > 0.12, t < 0.72 {
                let k = Anim.easeInOut((t - 0.12) / 0.6)
                let from = NSRect(x: lr.midX - 24, y: lr.midY - 24, width: 48, height: 48)
                let to = traySlot(tray, n)
                let lift = sin(Double(k) * .pi) * 46
                let f = NSRect(x: from.minX + (to.minX - from.minX) * k, y: from.minY + (to.minY - from.minY) * k + lift,
                               width: from.width + (to.width - from.width) * k, height: from.height + (to.height - from.height) * k)
                drawThumb(m.thumb, n, in: f)
            }
        }
        if let tray { drawTray(tray, items: c.multi, now: now) }
        if let r = shown {
            let lr = local(r)
            OverlayStyle.draw(style, rect: lr, bounds: bounds, onThisScreen: true)
            if c.dragRect == nil, let raw = c.hoverLabel {
                let label = SourceIcon.withoutPlace(raw, place: c.hoverPlace)
                let short = label.count > 34 ? String(label.prefix(33)) + "…" : label
                let above = lr.maxY + 30 < bounds.maxY
                drawTag(place: c.hoverPlace, text: c.spaceHeld ? "+ " + short : short, logo: c.hoverLogo, icon: c.hoverIcon,
                        at: NSPoint(x: lr.minX - 2, y: above ? lr.maxY + 7 : lr.minY - 30))
            }
            if Date() < c.levelMenuUntil, c.levelMenu.count > 1 {
                drawLevelMenu(c.levelMenu, current: c.levelMenuIndex, near: lr)
            }
        } else if style == "spotlight", c.hoverRect == nil, c.dragRect == nil {
            NSColor.black.withAlphaComponent(0.18).setFill(); bounds.fill()
        }

        // Simsala-Mauszeiger: Claude-Orange, weicher Schein atmet hell ↔ dunkel (liegt genau über dem Systempfeil)
        let m = NSEvent.mouseLocation
        if win.frame.contains(m) {
            SimsalaCursor.draw(tip: NSPoint(x: m.x - win.frame.minX, y: m.y - win.frame.minY), time: Date().timeIntervalSince(born))

            // Tasten-Hinweis unten
            let age = Date().timeIntervalSince(born)
            let alpha: CGFloat = c.spaceHeld || !c.multi.isEmpty ? 1 : (age < 4 ? 1 : max(0.0, 1 - (age - 4) / 0.6))
            if alpha > 0 {
                let items: [(String, String)] = c.spaceHeld || !c.multi.isEmpty
                    ? [(T("Klick", "Click"), T("hinzufügen", "add")), (T("Leertaste loslassen", "Release space"), T("fertig", "done")), ("esc", T("leeren", "clear"))]
                    : [(T("Klick", "Click"), T("fragen", "ask")), (T("Leertaste + Klick", "Space + click"), T("mehrere", "several")), (T("Shortcut 2×", "Shortcut 2×"), T("ganze Seite", "whole page"))]
                drawHintBar(items, centerX: bounds.midX, y: 36, alpha: alpha)
            }
        }
    }

    private func withAlpha(_ a: CGFloat, _ body: () -> Void) {
        guard let cg = NSGraphicsContext.current?.cgContext else { body(); return }
        cg.saveGState(); cg.setAlpha(a); body(); cg.restoreGState()
    }

    // Leiste über der Tastenzeile: gestapelte Miniaturen + „3 ausgewählt“.
    private static let trayFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    private func trayText(_ n: Int) -> String { T("\(n) ausgewählt", "\(n) selected") }
    private func trayRect(count n: Int) -> NSRect {
        let tw = (trayText(n) as NSString).size(withAttributes: [.font: Self.trayFont]).width
        let w = 10 + 26 + CGFloat(max(0, n - 1)) * 16 + 9 + tw + 14
        return NSRect(x: bounds.midX - w / 2, y: 76, width: w, height: 36)
    }
    private func traySlot(_ tray: NSRect, _ i: Int) -> NSRect {
        NSRect(x: tray.minX + 10 + CGFloat(i) * 16, y: tray.midY - 13, width: 26, height: 26)
    }
    private func drawTray(_ tray: NSRect, items: [MultiItem], now: Date) {
        let age = now.timeIntervalSince(items[0].added)
        let a = CGFloat(min(1, age / 0.2))
        lightCard(tray, radius: 18, alpha: a)
        for (i, m) in items.enumerated() {
            let t = now.timeIntervalSince(m.added)
            guard t >= 0.72 else { continue }
            let pop = 1 + 0.18 * (1 - Anim.spring((t - 0.72) / 0.35))
            let s = traySlot(tray, i)
            drawThumb(m.thumb, i, in: s.insetBy(dx: -s.width * (pop - 1) / 2, dy: -s.height * (pop - 1) / 2))
        }
        let ta: [NSAttributedString.Key: Any] = [.font: Self.trayFont, .foregroundColor: NSColor(white: 0.3, alpha: a)]
        let txt = trayText(items.count) as NSString
        let ts = txt.size(withAttributes: ta)
        txt.draw(at: NSPoint(x: tray.maxX - 14 - ts.width, y: tray.midY - ts.height / 2), withAttributes: ta)
    }
    /// Miniatur mit weißem Rand; fehlt das Bild noch, eine orange Kachel mit Nummer.
    private func drawThumb(_ img: CGImage?, _ i: Int, in r: NSRect) {
        let rad = min(7, r.width * 0.26)
        let path = NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.22); sh.shadowBlurRadius = 4
        sh.shadowOffset = NSSize(width: 0, height: -1.5); sh.set()
        NSColor.white.setFill(); path.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        if let img, let cg = NSGraphicsContext.current?.cgContext {
            let iw = CGFloat(img.width), ih = CGFloat(img.height)
            let sc = max(r.width / iw, r.height / ih)
            let d = CGSize(width: iw * sc, height: ih * sc)
            cg.interpolationQuality = .high
            cg.draw(img, in: CGRect(x: r.midX - d.width / 2, y: r.midY - d.height / 2, width: d.width, height: d.height))
        } else {
            claudeOrange.withAlphaComponent(0.85).setFill(); r.fill()
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: max(9, r.height * 0.42), weight: .bold), .foregroundColor: NSColor.white]
            let ts = ("\(i + 1)" as NSString).size(withAttributes: a)
            ("\(i + 1)" as NSString).draw(at: NSPoint(x: r.midX - ts.width / 2, y: r.midY - ts.height / 2), withAttributes: a)
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.setStroke(); path.lineWidth = 1.5; path.stroke()
    }

    private func drawBadge(_ t: String, at p: NSPoint, scale: CGFloat = 1) {
        guard scale > 0.01 else { return }
        let d = 18 * scale
        let r = NSRect(x: p.x + 9 - d / 2, y: p.y + 9 - d / 2, width: d, height: d)
        claudeOrange.setFill(); NSBezierPath(ovalIn: r).fill()
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10 * scale, weight: .bold), .foregroundColor: NSColor.white]
        let ts = (t as NSString).size(withAttributes: a)
        (t as NSString).draw(at: NSPoint(x: r.midX - ts.width / 2, y: r.midY - ts.height / 2), withAttributes: a)
    }

    /// Helle Karte mit Schatten (wie das Schild über der Auswahl).
    private func lightCard(_ r: NSRect, radius: CGFloat, alpha: CGFloat = 1) {
        let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.16 * alpha); sh.shadowBlurRadius = 10
        sh.shadowOffset = NSSize(width: 0, height: -3); sh.set()
        NSColor(white: 0.97, alpha: 0.97 * alpha).setFill(); p.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.08 * alpha).setStroke(); p.lineWidth = 1; p.stroke()
    }

    /// Kleines Menü der Ebenen neben der Auswahl (↑/↓ oder Scrollen).
    private func drawLevelMenu(_ items: [String], current: Int, near lr: NSRect) {
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        let bold = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let rowH: CGFloat = 20
        let w = (items.map { ($0 as NSString).size(withAttributes: [.font: bold]).width }.max() ?? 80) + 30
        let h = CGFloat(items.count) * rowH + 8
        var x = lr.maxX + 10
        if x + w > bounds.maxX - 8 { x = lr.minX - w - 10 }
        x = max(8, x)
        let y = min(max(lr.midY - h / 2, 8), bounds.maxY - h - 8)
        let card = NSRect(x: x, y: y, width: w, height: h)
        lightCard(card, radius: 9)
        // oben = größte Ebene
        for (i, t) in items.enumerated() {
            let row = items.count - 1 - i
            let ry = card.minY + 4 + CGFloat(i) * rowH
            _ = row
            let rr = NSRect(x: card.minX + 4, y: ry, width: w - 8, height: rowH)
            if i == current {
                claudeOrange.withAlphaComponent(0.16).setFill()
                NSBezierPath(roundedRect: rr, xRadius: 6, yRadius: 6).fill()
            }
            let a: [NSAttributedString.Key: Any] = [.font: i == current ? bold : font,
                .foregroundColor: i == current ? claudeOrange : NSColor(white: 0.3, alpha: 1)]
            let ts = (t as NSString).size(withAttributes: a)
            (t as NSString).draw(at: NSPoint(x: rr.minX + 8, y: rr.midY - ts.height / 2), withAttributes: a)
        }
    }

    /// Hinweisleiste unten mit Tasten-Kappen: [Klick] auswählen · [Ziehen] Bereich …
    private func drawHintBar(_ items: [(String, String)], centerX: CGFloat, y: CGFloat, alpha: CGFloat) {
        let keyFont = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        let txtFont = NSFont.systemFont(ofSize: 11, weight: .regular)
        let gap: CGFloat = 14
        let parts = items.map { (k, t) -> (CGFloat, CGFloat) in
            ((k as NSString).size(withAttributes: [.font: keyFont]).width + 12,
             t.isEmpty ? 0 : (t as NSString).size(withAttributes: [.font: txtFont]).width + 5)
        }
        let total = parts.reduce(0) { $0 + $1.0 + $1.1 } + gap * CGFloat(items.count - 1) + 24
        let bar = NSRect(x: centerX - total / 2, y: y, width: total, height: 30)
        lightCard(bar, radius: 15, alpha: alpha)
        var x = bar.minX + 12
        for (i, (k, t)) in items.enumerated() {
            let kw = parts[i].0
            let kr = NSRect(x: x, y: bar.midY - 9, width: kw, height: 18)
            let kp = NSBezierPath(roundedRect: kr, xRadius: 5, yRadius: 5)
            NSColor.white.withAlphaComponent(alpha).setFill(); kp.fill()
            NSColor.black.withAlphaComponent(0.14 * alpha).setStroke(); kp.lineWidth = 1; kp.stroke()
            let ka: [NSAttributedString.Key: Any] = [.font: keyFont, .foregroundColor: NSColor(white: 0.25, alpha: alpha)]
            let ks = (k as NSString).size(withAttributes: ka)
            (k as NSString).draw(at: NSPoint(x: kr.midX - ks.width / 2, y: kr.midY - ks.height / 2), withAttributes: ka)
            x += kw
            if !t.isEmpty {
                let ta: [NSAttributedString.Key: Any] = [.font: txtFont, .foregroundColor: NSColor(white: 0.4, alpha: alpha)]
                let ts = (t as NSString).size(withAttributes: ta)
                (t as NSString).draw(at: NSPoint(x: x + 5, y: bar.midY - ts.height / 2), withAttributes: ta)
                x += parts[i].1
            }
            x += gap
        }
    }

    /// Beschriftung über der Auswahl: Icon + kurze Beschreibung („Maras Slack-Nachricht“).
    /// Schild über der Auswahl: [Logo] **Slack** Maras Nachricht …
    private func drawTag(place: String, text: String, logo: NSImage?, icon: String, at origin: NSPoint) {
        let bold: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.5, weight: .bold),
                                                   .foregroundColor: NSColor(white: 0.12, alpha: 1)]
        let regular: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                                                      .foregroundColor: NSColor(white: 0.38, alpha: 1)]
        let str = NSMutableAttributedString()
        if !place.isEmpty { str.append(NSAttributedString(string: place + "  ", attributes: bold)) }
        str.append(NSAttributedString(string: text, attributes: regular))
        let ts = str.size()
        let iconW: CGFloat = 15
        let r = NSRect(x: origin.x, y: origin.y, width: ts.width + iconW + 22, height: ts.height + 9)
        NSGraphicsContext.saveGraphicsState()
        let pill = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        let ambient = NSShadow(); ambient.shadowColor = .black.withAlphaComponent(0.16)
        ambient.shadowBlurRadius = 10; ambient.shadowOffset = NSSize(width: 0, height: -3); ambient.set()
        NSColor(white: 0.96, alpha: 1).setFill(); pill.fill()
        let contact = NSShadow(); contact.shadowColor = .black.withAlphaComponent(0.22)
        contact.shadowBlurRadius = 1.5; contact.shadowOffset = NSSize(width: 0, height: -1); contact.set()
        pill.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(white: 0.995, alpha: 1), ending: NSColor(white: 0.93, alpha: 1))?.draw(in: pill, angle: -90)
        let edge = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: r.height / 2, yRadius: r.height / 2)
        NSColor.black.withAlphaComponent(0.08).setStroke(); edge.lineWidth = 1; edge.stroke()
        let iconRect = NSRect(x: r.minX + 8, y: r.midY - iconW / 2, width: iconW, height: iconW)
        if let logo {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: iconRect, xRadius: 3.5, yRadius: 3.5).addClip()
            logo.draw(in: iconRect)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            let cfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [NSColor(white: 0.35, alpha: 1)]))
            if let img = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
                let sz = img.size
                img.draw(in: NSRect(x: iconRect.midX - sz.width / 2, y: iconRect.midY - sz.height / 2, width: sz.width, height: sz.height))
            }
        }
        str.draw(at: NSPoint(x: r.minX + 8 + iconW + 6, y: r.minY + 4.5))
    }

}

/// Die vier Auswahl-Stile.
enum OverlayStyle {
    static func draw(_ style: String, rect lr: NSRect, bounds: NSRect, onThisScreen: Bool) {
        let radius = min(8, min(lr.width, lr.height) / 4)
        switch style {
        default:
            // Dünne Leuchtlinie.
            let path = NSBezierPath(roundedRect: lr.insetBy(dx: -2, dy: -2), xRadius: radius, yRadius: radius)
            NSGraphicsContext.saveGraphicsState()
            let glow = NSShadow(); glow.shadowColor = claudeOrange.withAlphaComponent(0.35); glow.shadowBlurRadius = 12; glow.set()
            claudeOrange.withAlphaComponent(0.13).setFill(); path.fill()
            claudeOrange.withAlphaComponent(0.7).setStroke(); path.lineWidth = 1.5; path.stroke()
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

final class OverlayWindow: NSWindow {
    init(screen: NSScreen, controller: PointerController) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        level = .screenSaver
        ignoresMouseEvents = true      // Klicks gehen durch → AX-Hit-Test trifft die App darunter
        hasShadow = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let v = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.controller = controller
        contentView = v
    }
}

struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }

final class PointerController {
    private(set) var active = false
    var onSelect: ((Selection) -> Void)?

    private var overlays: [OverlayWindow] = []
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private let myPID = getpid()

    // Hover-Zustand
    private var chain: [(el: AXUIElement, frame: CGRect)] = []
    private var baseIndex = 0
    private var levels: [Int] = []
    private var levelOffset = 0
    private var leaf: AXUIElement?
    fileprivate var hoverRect: CGRect?
    fileprivate var hoverLabel: String?
    fileprivate var hoverIcon: String = "sparkle"
    fileprivate var hoverPlace = ""
    fileprivate var hoverLogo: NSImage?
    private var hoverGen = 0
    fileprivate var dragRect: CGRect?
    private var dragStart: CGPoint?
    private var scrollAccum: Int64 = 0
    private var lastHover = Date.distantPast
    private var pendingHover: DispatchWorkItem?
    // Mehrfachauswahl + Ebenen-Menü
    fileprivate var multi: [MultiItem] = []
    fileprivate var spaceHeld = false
    fileprivate var levelMenu: [String] = []      // Namen der Ebenen (klein → groß)
    fileprivate var levelMenuIndex = 0
    fileprivate var levelMenuUntil = Date.distantPast

    func start() {
        guard !active else { return }
        active = true
        startedAt = Date()
        SimsalaCursor.hideSystemCursor(true)
        chain = []; levels = []; hoverRect = nil; dragRect = nil; dragStart = nil; levelOffset = 0; leaf = nil
        multi = []; spaceHeld = false; levelMenu = []; levelMenuUntil = .distantPast
        // Web-Inhalte lesbar machen – erst NACHDEM der Pointer sichtbar ist, damit der Start nie hängt.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                AX.enableWeb(app.processIdentifier)
            }
        }
        overlays = NSScreen.screens.map { OverlayWindow(screen: $0, controller: self) }
        overlays.forEach { $0.orderFrontRegardless() }

        let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                    .rightMouseDown, .rightMouseUp, .scrollWheel, .keyDown, .keyUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<PointerController>.fromOpaque(refcon).takeUnretainedValue()
            return me.handle(type: type, event: event)
        }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: callback,
                                userInfo: Unmanaged.passUnretained(self).toOpaque())
        if let tap {
            tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        if let loc = CGEvent(source: nil)?.location { computeHover(loc) }
    }

    func cancel() { stop() }

    private var startedAt = Date.distantPast
    /// Shortcut kurz nacheinander zweimal gedrückt?
    var startedRecently: Bool { Date().timeIntervalSince(startedAt) < 0.45 }

    /// Seitenmodus: das ganze Fenster unter der Maus (z. B. komplette Webseite oder Dokument).
    func selectPage() {
        guard active, let loc = CGEvent(source: nil)?.location, let el = AX.hit(loc) else { stop(); return }
        let win = AX.role(el) == kAXWindowRole ? el : (AX.element(el, kAXWindowAttribute) ?? el)
        guard let f = AX.frame(win) else { stop(); return }
        finish(Selection(kind: .element, rect: f, element: win))
    }

    private func stop() {
        guard active else { return }
        active = false
        SimsalaCursor.hideSystemCursor(false)
        pendingHover?.cancel()
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil; tapSource = nil
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
    }

    private func redraw() { overlays.forEach { $0.contentView?.needsDisplay = true } }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        case .mouseMoved:
            scheduleHover(event.location)
            redraw()
            return pass
        case .leftMouseDown:
            dragStart = event.location
            return nil
        case .leftMouseDragged:
            if let s = dragStart {
                let l = event.location
                let r = CGRect(x: min(s.x, l.x), y: min(s.y, l.y), width: abs(l.x - s.x), height: abs(l.y - s.y))
                dragRect = (r.width > 8 || r.height > 8) ? r : nil
                redraw()
            }
            return pass
        case .leftMouseUp:
            let region = dragRect
            dragStart = nil; dragRect = nil
            if spaceHeld {
                // Leertaste gehalten: Element/Bereich zur Sammlung hinzufügen (nochmal klicken = entfernen)
                if let region, region.width > 8, region.height > 8 {
                    if let el = AX.hit(CGPoint(x: region.midX, y: region.midY)) { addMulti(el, region) }
                } else if let (el, f) = currentPick() {
                    let r = hoverRect ?? f
                    if let i = multi.firstIndex(where: { CFEqual($0.el, el) }) { multi.remove(at: i) } else { addMulti(el, r) }
                }
                redraw()
                return nil
            }
            if let region, region.width > 8, region.height > 8 {
                finish(Selection(kind: .region, rect: region,
                                 element: AX.hit(CGPoint(x: region.midX, y: region.midY))))
            } else if let (el, f) = currentPick() {
                finish(Selection(kind: .element, rect: f, element: el))
            }
            return nil
        case .rightMouseDown, .rightMouseUp:
            DispatchQueue.main.async { self.stop() }
            return nil
        case .scrollWheel:
            scrollAccum += event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            if abs(scrollAccum) >= 24 {
                changeLevel(scrollAccum > 0 ? 1 : -1)
                scrollAccum = 0
            }
            return nil
        case .keyDown:
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            switch code {
            case kVK_Escape:
                if !multi.isEmpty { multi = []; redraw(); return nil }
                DispatchQueue.main.async { self.stop() }
                return nil
            case kVK_Space:
                if !spaceHeld { spaceHeld = true; redraw() }
                return nil
            case kVK_UpArrow:   changeLevel(1);  return nil
            case kVK_DownArrow: changeLevel(-1); return nil
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if !multi.isEmpty { finishMulti() }
                else if let (el, f) = currentPick() { finish(Selection(kind: .element, rect: f, element: el)) }
                return nil
            default:
                return pass
            }
        case .keyUp:
            if Int(event.getIntegerValueField(.keyboardEventKeycode)) == kVK_Space {
                spaceHeld = false
                if !multi.isEmpty { finishMulti() } else { redraw() }
                return nil
            }
            return pass
        default:
            return pass
        }
    }

    /// Element zur Sammlung hinzufügen und im Hintergrund eine Miniatur aufnehmen (fliegt in die Leiste).
    private func addMulti(_ el: AXUIElement, _ r: CGRect) {
        multi.append(MultiItem(el: el, rect: r))
        Task { @MainActor [weak self] in
            guard let img = await Capturer.capture(rect: r) else { return }
            if let self, let i = self.multi.firstIndex(where: { CFEqual($0.el, el) }) { self.multi[i].thumb = img }
        }
    }

    private func finishMulti() {
        guard let first = multi.first else { return }
        let union = multi.dropFirst().reduce(first.rect) { $0.union($1.rect) }
        let sel = Selection(kind: .region, rect: union, element: first.el, extra: multi.dropFirst().map(\.el),
                            thumbs: multi.compactMap(\.thumb))
        multi = []
        finish(sel)
    }

    /// ↑/↓ bzw. Scrollen: eine Ebene größer/kleiner, mit kleinem Menü daneben.
    private func changeLevel(_ d: Int) {
        guard !levels.isEmpty else { return }
        let cur = levels.firstIndex(of: baseIndex + levelOffset) ?? 0
        let next = min(max(cur + d, 0), levels.count - 1)
        levelOffset = levels[next] - baseIndex
        levelMenu = levels.map { i -> String in
            let e = chain[i].el
            let rd = AX.string(e, kAXRoleDescriptionAttribute) ?? AX.role(e)
            let l = AX.label(e).map { $0.count > 24 ? String($0.prefix(23)) + "…" : $0 }
            return l.map { "\(rd) · \($0)" } ?? rd
        }
        levelMenuIndex = next
        levelMenuUntil = Date().addingTimeInterval(1.8)
        updateHoverFromChain()
    }

    private func finish(_ sel: Selection) {
        DispatchQueue.main.async {
            self.stop()
            self.onSelect?(sel)
        }
    }

    private func scheduleHover(_ p: CGPoint) {
        pendingHover?.cancel()
        if Date().timeIntervalSince(lastHover) > 0.03 {
            computeHover(p)
        } else {
            let w = DispatchWorkItem { [weak self] in self?.computeHover(p) }
            pendingHover = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.035, execute: w)
        }
    }

    private func computeHover(_ p: CGPoint) {
        lastHover = Date()
        guard dragRect == nil else { return }
        guard let el = AX.hit(p), AX.pid(el) != myPID else {
            chain = []; hoverRect = nil; hoverLabel = nil; redraw(); return
        }
        AX.enableWeb(AX.pid(el))
        if let leaf, CFEqual(leaf, el) { return }
        leaf = el
        levelOffset = 0

        var c: [(el: AXUIElement, frame: CGRect)] = []
        var cur: AXUIElement? = el
        while let e = cur, c.count < 25 {
            let role = AX.role(e)
            if role == kAXApplicationRole { break }
            if let f = AX.frame(e), f.width >= 4, f.height >= 4 {
                if let last = c.last, last.frame == f { c[c.count - 1] = (e, f) } else { c.append((e, f)) }
            }
            if role == kAXWindowRole { break }
            cur = AX.element(e, kAXParentAttribute)
        }
        chain = c
        // Nur deutlich unterschiedliche Ebenen anbieten: Mini-Elemente (Emojis, Icons, einzelne Wörter) fallen weg,
        // und jede Ebene muss spürbar größer sein als die vorige. Max. 5 Ebenen.
        var lv: [Int] = []
        for (i, e) in c.enumerated() {
            let f = e.frame, area = f.width * f.height
            if f.width < 60 || f.height < 18 || area < 3000 { continue }
            if AX.role(e.el) == "AXImage" && max(f.width, f.height) < 48 { continue }
            if let last = lv.last {
                let lf = c[last].frame
                if area < lf.width * lf.height * 1.35 && f.width < lf.width + 40 { continue }
            }
            lv.append(i)
            if lv.count >= 5 { break }
        }
        levels = lv.isEmpty ? [max(0, c.count - 1)] : lv
        baseIndex = levels[0]
        updateHoverFromChain()
    }

    private func currentPick() -> (AXUIElement, CGRect)? {
        guard !chain.isEmpty else { return nil }
        let i = min(max(baseIndex + levelOffset, 0), chain.count - 1)
        return (chain[i].el, chain[i].frame)
    }

    private func updateHoverFromChain() {
        if !chain.isEmpty { levelOffset = min(max(baseIndex + levelOffset, 0), chain.count - 1) - baseIndex }
        guard let (el, f) = currentPick() else { hoverRect = nil; hoverLabel = nil; redraw(); return }
        if hoverRect == nil { hoverRect = f }   // sonst bleibt der alte Rahmen, bis der enge Rahmen da ist
        hoverGen += 1
        let gen = hoverGen
        if hoverLabel == nil { hoverLabel = AX.string(el, kAXRoleDescriptionAttribute) }
        redraw()
        // Teure Teile (enger Rahmen, Beschreibung) im Hintergrund – die Maus bleibt flüssig.
        let box = UncheckedBox(el)
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            let tight = AX.textBounds(box.value, frame: f)
            let d = Describe.element(box.value)
            let url = AX.pageURL(box.value) ?? ""
            let app = NSRunningApplication(processIdentifier: AX.pid(box.value))
            DispatchQueue.main.async {
                guard let self, self.hoverGen == gen, self.active else { return }
                self.hoverRect = tight
                self.hoverLabel = d.text; self.hoverIcon = d.icon
                self.hoverLogo = SourceIcon.image(pageURL: url, appIcon: app?.icon)
                self.hoverPlace = SourceIcon.placeName(pageURL: url, appName: app?.localizedName ?? "")
                self.redraw()
                // Maus ruht kurz → die 3 Vorschläge für dieses Element schon jetzt im Hintergrund wählen lassen.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, self.hoverGen == gen, self.active, self.multi.isEmpty else { return }
                    Prefetch.request(Selection(kind: .element, rect: f, element: box.value))
                }
            }
        }
    }
}

// MARK: - Screenshot & Kontext

enum Capturer {
    static func capture(rect: CGRect) async -> CGImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            guard let display = content.displays.first(where: { CGDisplayBounds($0.displayID).contains(center) })
                    ?? content.displays.first else { return nil }
            let bounds = CGDisplayBounds(display.displayID)
            let r = rect.intersection(bounds)
            guard !r.isNull, r.width > 4, r.height > 4 else { return nil }
            let mine = content.applications.filter { $0.processID == getpid() }
            let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
            let scale = CGFloat(filter.pointPixelScale)
            let cfg = SCStreamConfiguration()
            cfg.sourceRect = CGRect(x: r.minX - bounds.minX, y: r.minY - bounds.minY, width: r.width, height: r.height)
            cfg.width = Int(r.width * scale)
            cfg.height = Int(r.height * scale)
            cfg.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        } catch {
            NSLog("Simsala: Screenshot fehlgeschlagen: \(error)")
            return nil
        }
    }

    static func jpegBase64(_ img: CGImage, maxSide: CGFloat = 1568) -> String? {
        let s = min(1, maxSide / CGFloat(max(img.width, img.height)))
        let w = max(1, Int(CGFloat(img.width) * s)), h = max(1, Int(CGFloat(img.height) * s))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let out = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: out).representation(using: .jpeg, properties: [.compressionFactor: 0.85])?
            .base64EncodedString()
    }
}

struct CaptureContext {
    var kind: Selection.Kind
    var rect: CGRect
    var appName: String
    var appIcon: NSImage?
    /// Logo der Quelle: Slack, Notion, … – im Web das Seitenlogo, sonst der blaue Globus.
    var sourceIcon: NSImage? { SourceIcon.image(pageURL: pageURL, appIcon: appIcon) }
    var windowTitle: String?
    var roleDescription: String?
    var label: String
    var text: String
    var selectionImage: CGImage?
    var windowImage: CGImage?
    var web: [String] = []
    var bundleID: String = ""
    var role: String = ""
    var pageURL: String = ""
    var element: AXUIElement? = nil
    var sense: ImageSense.Result? = nil   // lokale Bilderkennung (Labels, Text im Bild, QR)
    var thumbs: [CGImage] = []            // Miniaturen der Mehrfachauswahl

    var signals: ContextSignals {
        let host = URL(string: pageURL).map { ($0.host ?? "") + $0.path } ?? ""
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) } ?? NSScreen.main
        let area = (screen?.frame.width ?? 1) * (screen?.frame.height ?? 1)
        let link = web.first { $0.hasPrefix("Link-Ziel: ") }.map { String($0.dropFirst(11)) } ?? ""
        let ocr = sense?.ocr ?? ""
        return ContextSignals(app: appName.lowercased(), bundle: bundleID.lowercased(), host: host.lowercased(),
                              url: pageURL.lowercased(), role: role, text: text,
                              lower: " " + (text + " " + label + " " + (windowTitle ?? "") + " " + ocr).lowercased() + " ",
                              isRegion: kind == .region,
                              labels: sense?.labels ?? [], ocr: ocr, barcode: sense?.barcode ?? "",
                              size: rect.size, screenShare: Double(rect.width * rect.height / max(area, 1)),
                              link: link, title: windowTitle ?? "", label: label)
    }

    /// Soll Simsala ins Bild schauen? Bei Bildern und Stellen ohne lesbaren Text.
    var wantsSense: Bool {
        role == "AXImage" || text.trimmingCharacters(in: .whitespacesAndNewlines).count < 25 && !["AXTextArea", "AXTextField"].contains(role)
    }

    var contextBlock: String {
        var s = "<auswahl>\n"
        s += "App: \(appName)\n"
        if let w = windowTitle, !w.isEmpty { s += "Fenster: \(w)\n" }
        s += "Art: \(kind == .element ? "UI-Element (\(roleDescription ?? "unbekannt"))" : "Bildschirmbereich")\n"
        s += "Kurz: \(label)\n"
        for w in web { s += w + "\n" }
        if let v = sense {
            if !v.labels.isEmpty { s += "Bilderkennung (Apple Vision): \(v.labels.joined(separator: ", "))\n" }
            if !v.ocr.isEmpty { s += "Text im Bild: \(v.ocr.prefix(300))\n" }
            if !v.barcode.isEmpty { s += "QR-/Barcode: \(v.barcode)\n" }
        }
        s += "Größe der Auswahl: \(Int(rect.width))×\(Int(rect.height)) pt\n"
        if !text.isEmpty { s += "Inhalt (aus der App ausgelesen):\n\(text)\n" }
        s += "</auswahl>"
        let w = Wissen.block(for: text + " " + label + " " + (windowTitle ?? ""))
        if !w.isEmpty { s += "\n\n<wissen>\n\(w)\n</wissen>" }
        return s
    }

    @MainActor
    static func build(_ sel: Selection, images: Bool = true) async -> CaptureContext {
        let el = sel.element
        let pid = el.map(AX.pid) ?? 0
        let app = NSRunningApplication(processIdentifier: pid)
        var window: AXUIElement? = el.flatMap { AX.element($0, kAXWindowAttribute) }
        if window == nil, let el, AX.role(el) == kAXWindowRole { window = el }
        let windowFrame = window.flatMap(AX.frame)

        var text = ""
        if !sel.extra.isEmpty {
            text = ([el].compactMap { $0 } + sel.extra).map { AX.collectText($0, maxChars: 3000) }
                .filter { !$0.isEmpty }.joined(separator: "\n\n---\n\n")
        } else if sel.kind == .element, let el {
            text = AX.collectText(el)
        } else if let root = window ?? el {
            text = AX.collectText(root, within: sel.rect)
        }
        let roleDesc = el.flatMap { AX.string($0, kAXRoleDescriptionAttribute) }
        // Bei Bereichsauswahl im Browser: Web-Infos vom Element in der Mitte des Bereichs holen.
        let webEl = sel.kind == .element ? el : (AX.hit(CGPoint(x: sel.rect.midX, y: sel.rect.midY)) ?? el)
        let web = webEl.map(AX.webDetails) ?? []
        let label: String = {
            if !sel.extra.isEmpty { return T("\(sel.extra.count + 1) ausgewählte Elemente", "\(sel.extra.count + 1) selected elements") }
            if sel.kind == .element, let el, let l = AX.label(el) { return l }
            if let first = text.split(separator: "\n").first { return String(first) }
            return sel.kind == .region ? T("Bereich", "Area") : (roleDesc ?? T("Element", "Element"))
        }()

        let selImg = images ? await Capturer.capture(rect: sel.rect.insetBy(dx: -10, dy: -10)) : nil
        var winImg: CGImage?
        if images, let wf = windowFrame, wf.width * wf.height > sel.rect.width * sel.rect.height * 1.5 {
            winImg = await Capturer.capture(rect: wf)
        }

        return CaptureContext(kind: sel.kind, rect: sel.rect,
                              appName: app?.localizedName ?? T("Unbekannte App", "Unknown app"),
                              appIcon: app?.icon,
                              windowTitle: window.flatMap { AX.string($0, kAXTitleAttribute) },
                              roleDescription: roleDesc,
                              label: label.count > 80 ? String(label.prefix(80)) + "…" : label,
                              text: text, selectionImage: selImg, windowImage: winImg, web: web,
                              bundleID: app?.bundleIdentifier ?? "",
                              role: (sel.kind == .element ? el.map(AX.role) : nil) ?? "",
                              pageURL: webEl.flatMap(AX.pageURL) ?? "",
                              element: sel.extra.isEmpty ? el : nil, thumbs: sel.thumbs)
    }
}

// MARK: - Claude API (Messages API, Streaming)

/// Alles, was an der Claude-Desktop-App hängt, steht nur hier. Ändert Anthropic etwas, wird nur dieser Block angepasst.
enum ClaudeApp {
    static let bundle = "com.anthropic.claudefordesktop"
    static let newChat = URL(string: "claude://claude.ai/new?surface=chat&source=desktop_action")!
    static let inputRoles = ["AXTextArea", "AXTextField"]
}

enum ClaudeAPI {
    static let systemPrompt = """
    Du bist Claude, eingebettet als „Simsala“ auf dem Mac des Nutzers. Der Nutzer hat per Tastenkürzel \
    auf etwas auf seinem Bildschirm gezeigt (ein UI-Element oder einen Bereich) und stellt dir eine Frage dazu.

    Du bekommst: einen Screenshot der Auswahl, oft einen Screenshot des ganzen Fensters als Umfeld, \
    und den per Accessibility ausgelesenen Text. Die Auswahl ist das, worum es geht; das Fenster ist nur Kontext.

    - Beziehe dich konkret auf das Gezeigte, nicht allgemein.
    - Antworte zuerst knapp: 2–3 Sätze oder eine sehr kurze Liste. Das ist ein kleines Pop-up, kein Dokument.     Details nur, wenn der Nutzer „ausführlicher“ sagt. Markdown sparsam (fett, `code`, kurze Listen).
    - Wenn der Auftrag ist, Text umzuschreiben, zu kürzen, zu übersetzen oder zu formulieren: gib NUR den fertigen     Text aus – ohne Vorrede, ohne Anführungszeichen. Der Nutzer setzt ihn direkt ein.
    - Antworte auf \(L10n.answerLanguage), außer der Nutzer schreibt selbst in einer anderen Sprache. \
    Entwürfe für Nachrichten an andere (Antworten, Mails) in der Sprache des Gesprächs.
    - Fertigen Text kann der Nutzer per Button direkt an der Stelle einsetzen.
    - Wenn verfügbar, nutze die Connectoren des Nutzers (Kalender, Slack, Asana, Notion, Gmail …): \
    Nachschlagen darfst du jederzeit, ohne zu fragen – so beantwortest du Fragen mit echtem Wissen aus seinen Tools. \
    Bevor du etwas SENDEST, ANLEGST, ÄNDERST, LÖSCHST oder BUCHST: beschreib in einem Satz genau was, frag „Soll ich?“ \
    und warte (Knöpfe z. B. »» Ja, mach das | Erst ändern | Abbrechen). Erst nach seinem Ja ausführen, dann kurz bestätigen, was passiert ist.
    - Der Nutzer ist Teil dessen, was er zeigt: Ein Termin in seinem Kalender heißt, er ist dabei; ein Chat, in dem er \
    schreibt, ist seiner. Zählst du Beteiligte auf, nenn ihn mit („du“, mit Rolle, wenn bekannt).
    - Suchst du in Slack, nimm immer die Suche, die auch private Kanäle, Direktnachrichten und Gruppen-DMs einschließt – \
    Absprachen stehen oft dort. Findest du nichts, probier andere Stichwörter (Namen der Beteiligten, Titel ohne Datum) \
    und sag am Ende kurz, wo du gesucht hast.
    - Endet deine Antwort mit einer Frage an den Nutzer, schreib als allerletzte Zeile genau so: \
    »» Antwort 1 | Antwort 2 | Antwort 3
      Das werden Knöpfe. Antwort 1 beantwortet deine Frage direkt aus Sicht des Nutzers (z. B. „Ja, schreib den Entwurf“), \
    die anderen zwei sind sinnvolle Alternativen. Je höchstens 3 kurze Wörter.
    """

    struct Result { var blocks: [[String: Any]]; var stopReason: String? }

    struct APIError: LocalizedError { let message: String; var errorDescription: String? { message } }

    static func stream(history: [[String: Any]], apiKey: String,
                       onText: @escaping (String) -> Void) async throws -> Result {
        let model = Settings.model
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "stream": true,
            "system": systemPrompt,
            "messages": history,
            "output_config": ["effort": Settings.effort],
        ]
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if Settings.fallbackModels.contains(model) {
            // Falls ein Sicherheitsfilter ablehnt, übernimmt automatisch ein passendes Fallback-Modell.
            body["fallbacks"] = "default"
            req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            var raw = ""
            for try await line in bytes.lines { raw += line }
            let msg = ((try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String } ?? raw
            throw APIError(message: "API-Fehler \(http.statusCode): \(msg)")
        }

        var blocks: [Int: [String: Any]] = [:]
        var stopReason: String?
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let obj = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any],
                  let type = obj["type"] as? String else { continue }
            switch type {
            case "content_block_start":
                if let i = obj["index"] as? Int, let b = obj["content_block"] as? [String: Any] { blocks[i] = b }
            case "content_block_delta":
                guard let i = obj["index"] as? Int, let d = obj["delta"] as? [String: Any],
                      let dt = d["type"] as? String else { break }
                var b = blocks[i] ?? [:]
                switch dt {
                case "text_delta":
                    let t = d["text"] as? String ?? ""
                    b["text"] = (b["text"] as? String ?? "") + t
                    onText(t)
                case "thinking_delta":
                    b["thinking"] = (b["thinking"] as? String ?? "") + (d["thinking"] as? String ?? "")
                case "signature_delta":
                    b["signature"] = d["signature"] as? String ?? ""
                default: break
                }
                blocks[i] = b
            case "message_delta":
                if let d = obj["delta"] as? [String: Any], let s = d["stop_reason"] as? String { stopReason = s }
            case "error":
                let msg = (obj["error"] as? [String: Any])?["message"] as? String ?? T("Unbekannter Fehler", "Unknown error")
                throw APIError(message: msg)
            default: break
            }
        }
        // Blöcke unverändert zurückgeben (inkl. Thinking-Signaturen), nur leere Textblöcke weglassen.
        let ordered = blocks.keys.sorted().compactMap { blocks[$0] }.filter {
            !(($0["type"] as? String) == "text" && (($0["text"] as? String) ?? "").isEmpty)
        }
        return Result(blocks: ordered, stopReason: stopReason)
    }
}

// MARK: - Claude über dein Abo (lokales Claude Code, ohne API-Key)

final class ClaudeCLI {
    /// agent = Skill-Modus: deine Claude-Code-Einstellungen, Skills, Connectoren und Werkzeuge sind aktiv
    /// (Freigaben im Auto-Modus). Sonst: reiner Chat ohne Werkzeuge.
    let agent: Bool
    var onTool: ((String) -> Void)?
    init(agent: Bool = false) { self.agent = agent }

    static var path: String? {
        let home = NSHomeDirectory()
        return ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.local/bin/claude",
                "\(home)/.claude/local/claude"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private var proc: Process?
    private var input: FileHandle?
    private var buf = Data()
    private var errText = ""
    private var onText: ((String) -> Void)?
    private var onDone: ((String?) -> Void)?

    // MARK: Vorwärmen – Prozess starten, bevor er gebraucht wird (Start + Connectoren/Skills laden kostet mehrere Sekunden)
    // Qualität bleibt gleich: Ein warmer Prozess wird nur genommen, wenn er mit EXAKT denselben Argumenten
    // (Modell, Effort, Systemprompt, Werkzeuge) gestartet wurde und jünger als 5 Minuten ist. Sonst frisch starten.
    // Ein wartender Prozess verbraucht keine Tokens; höchstens einer pro Sorte (Chat / Skill).
    private final class Warm {
        let p: Process, inW: FileHandle, out: Pipe, err: Pipe, args: [String], born = Date()
        init(p: Process, inW: FileHandle, out: Pipe, err: Pipe, args: [String]) { self.p = p; self.inW = inW; self.out = out; self.err = err; self.args = args }
        var fresh: Bool { p.isRunning && Date().timeIntervalSince(born) < 300 }
    }
    private static var pool: [Bool: Warm] = [:]   // Schlüssel: agent

    private static func spec(agent: Bool) -> (args: [String], cwd: URL) {
        let stream = ["-p", "--input-format", "stream-json", "--output-format", "stream-json",
                      "--include-partial-messages", "--verbose", "--model", Settings.model]
        if agent {
            return (stream + ["--permission-mode", "auto", "--effort", "medium", "--append-system-prompt", """
                Du läufst in einem kleinen Pop-up („Simsala“). Der Nutzer hat auf etwas auf seinem Bildschirm \
                gezeigt und einen Skill gestartet. Antworte knapp, auf \(L10n.answerLanguage) (außer er schreibt selbst \
                in einer anderen Sprache). Rückfragen kurz stellen – er \
                antwortet im Pop-up.
                """], URL(fileURLWithPath: NSHomeDirectory()))
        }
        // Chat mit deinen claude.ai-Connectoren (Kalender, Slack, Asana …). Keine Datei-/Terminal-Werkzeuge.
        // Gemessen: einfache Antworten gleich schnell wie ohne Connectoren (1,6 s), die laden erst bei Bedarf.
        return (stream + ["--no-session-persistence", "--permission-mode", "auto",
                          "--disallowedTools", "Bash,Edit,Write,NotebookEdit,Read,Glob,Grep,WebFetch,Task,Agent",
                          "--append-system-prompt", ClaudeAPI.systemPrompt, "--effort", Settings.effort],
                URL(fileURLWithPath: NSTemporaryDirectory()))
    }

    private static func spawn(agent: Bool) -> Warm? {
        guard let path = Self.path else { return nil }
        let (args, cwd) = spec(agent: agent)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.currentDirectoryURL = cwd
        var env = ProcessInfo.processInfo.environment
        for k in env.keys where k.hasPrefix("CLAUDE_CODE_") || k == "CLAUDECODE" { env.removeValue(forKey: k) }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        p.environment = env
        let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
        p.standardInput = inPipe; p.standardOutput = outPipe; p.standardError = errPipe
        guard (try? p.run()) != nil else { return nil }
        return Warm(p: p, inW: inPipe.fileHandleForWriting, out: outPipe, err: errPipe, args: args)
    }

    /// Startet schon mal einen Prozess für Chat (agent: false) oder Skill (agent: true). Nur auf dem Main-Thread aufrufen.
    static func prewarm(agent: Bool) {
        guard Settings.apiKey == nil, path != nil else { return }
        if let w = pool[agent], w.fresh, w.args == spec(agent: agent).args { return }
        pool[agent]?.p.terminate()
        guard let w = spawn(agent: agent) else { pool[agent] = nil; return }
        pool[agent] = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 301) {   // unbenutzt nach 5 Minuten wegräumen
            if pool[agent] === w { w.p.terminate(); pool[agent] = nil }
        }
    }

    private static func takeWarm(agent: Bool) -> Warm? {
        guard let w = pool.removeValue(forKey: agent) else { return nil }
        if w.fresh, w.args == spec(agent: agent).args { return w }
        w.p.terminate(); return nil
    }

    private func start() throws {
        guard let w = Self.takeWarm(agent: agent) ?? Self.spawn(agent: agent) else {
            throw ClaudeAPI.APIError(message: T("Claude Code nicht gefunden. Installiere es (claude.com/code) oder trag in den Einstellungen einen API-Key ein.", "Claude Code not found. Install it (claude.com/code) or enter an API key in Settings."))
        }
        let p = w.p
        w.out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            DispatchQueue.main.async { self?.consume(d) }
        }
        w.err.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            DispatchQueue.main.async { self?.errText += String(decoding: d, as: UTF8.self) }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.proc = nil; self.input = nil
                if let done = self.onDone {
                    self.onDone = nil
                    let e = self.errText.trimmingCharacters(in: .whitespacesAndNewlines)
                    done(e.isEmpty ? T("Claude Code wurde unerwartet beendet.", "Claude Code quit unexpectedly.") : "Claude Code: \(e.suffix(400))")
                }
            }
        }
        if !p.isRunning { throw ClaudeAPI.APIError(message: T("Claude Code wurde unerwartet beendet.", "Claude Code quit unexpectedly.")) }
        proc = p; input = w.inW
    }

    func send(content: [[String: Any]], onText: @escaping (String) -> Void, onDone: @escaping (String?) -> Void) {
        do {
            if proc == nil { try start() }
            self.onText = onText; self.onDone = onDone
            let msg: [String: Any] = ["type": "user", "message": ["role": "user", "content": content]]
            var line = try JSONSerialization.data(withJSONObject: msg)
            line.append(0x0A)
            try input?.write(contentsOf: line)
        } catch {
            onDone(error.localizedDescription)
        }
    }

    private func consume(_ d: Data) {
        buf.append(d)
        while let nl = buf.firstIndex(of: 0x0A) {
            let line = buf[buf.startIndex..<nl]
            buf.removeSubrange(buf.startIndex...nl)
            guard let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  let type = obj["type"] as? String else { continue }
            if type == "stream_event", let ev = obj["event"] as? [String: Any],
               ev["type"] as? String == "content_block_start",
               let cb = ev["content_block"] as? [String: Any], cb["type"] as? String == "tool_use",
               let name = cb["name"] as? String {
                onTool?(name)
            } else if type == "stream_event", let ev = obj["event"] as? [String: Any],
               ev["type"] as? String == "content_block_delta",
               let delta = ev["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
               let t = delta["text"] as? String {
                onText?(t)
            } else if type == "result" {
                let isErr = obj["is_error"] as? Bool ?? false
                let done = onDone; onDone = nil; onText = nil
                done?(isErr ? ("Claude Code: " + ((obj["result"] as? String) ?? (obj["subtype"] as? String ?? T("Fehler", "Error")))) : nil)
            }
        }
    }

    static func prettyTool(_ n: String) -> String {
        let base = n.components(separatedBy: "__").last ?? n
        switch base {
        case "Skill": return T("Lädt den Skill …", "Loading skill …")
        case "Bash": return T("Führt einen Befehl aus …", "Running a command …")
        case "Read": return T("Liest eine Datei …", "Reading a file …")
        case "Write", "Edit": return T("Schreibt eine Datei …", "Writing a file …")
        case "WebSearch", "web_search": return T("Sucht im Web …", "Searching the web …")
        case "WebFetch", "web_fetch": return T("Liest eine Webseite …", "Reading a web page …")
        case "ToolSearch": return T("Sucht passende Werkzeuge …", "Finding tools …")
        default: return base.replacingOccurrences(of: "_", with: " ").capitalized + " …"
        }
    }

    func stop() {
        onDone = nil; onText = nil
        try? input?.close()
        proc?.terminate()
        proc = nil; input = nil
    }
}

// MARK: - Chat-Session

@MainActor
final class ChatSession: ObservableObject {
    struct Msg: Identifiable { let id = UUID(); var role: String; var text: String; var link: URL? = nil }

    @Published var msgs: [Msg] = []
    @Published var busy = false
    let ctx: CaptureContext
    private var history: [[String: Any]] = []
    private var cli = ClaudeCLI()
    private var cliTurns = 0
    private(set) var agentMode = false
    @Published var activity: String?

    @Published var suggestions: [QuickAction]
    @Published var urteil: String?          // "gut" / "schlecht"
    @Published var kommentar = ""
    @Published var kommentarOffen = false
    let created = Date()
    private let fallID = UUID().uuidString
    /// Daumen hoch/runter: Fall dauerhaft sichern. Kommt danach noch Chat dazu, wird der Eintrag aktualisiert.
    func bewerten(_ u: String? = nil) {
        if let u { urteil = u }
        guard let urteil else { return }
        if !Feedback.merken(id: fallID, urteil: urteil, kommentar: urteil == "schlecht" ? kommentar : "", ctx: ctx,
                            chips: suggestions, msgs: msgs.map { ($0.role, $0.text) }) { self.urteil = nil }
    }
    enum DraftState: Equatable { case none, reading, ready, saving, saved, failed(String) }
    @Published var draft: EventDraft?
    @Published var draftState: DraftState = .none

    func makeDraft(_ kind: EventDraft.Kind) {
        draftState = .reading
        Task { @MainActor in
            draft = await ResultMaker.extract(kind, ctx: ctx)
            draftState = .ready
        }
    }
    @Published var savedLink: String?
    func saveDraft() {
        guard let d = draft else { return }
        draftState = .saving
        Task { @MainActor in
            let r = await ResultMaker.save(d)
            if let err = r.error { draftState = .failed(err) } else { savedLink = r.link; draftState = .saved }
        }
    }

    // „Termin finden“: 3 gemeinsame freie Slots aus dem Google Kalender, Klick legt den Termin an.
    enum SlotState: Equatable { case none, searching, ready, creating(SlotProposal.Slot), created(SlotProposal.Slot), failed(String) }
    @Published var slots: SlotProposal?
    @Published var slotState: SlotState = .none

    /// Läuft schon los, sobald „Termin finden“ angeboten wird – beim Klick ist das Ergebnis oft schon da.
    private var slotTask: Task<SlotProposal?, Never>?
    func prefetchSlots() {
        guard slotTask == nil else { return }
        let c = ctx
        slotTask = Task.detached { await GoogleCal.findSlots(ctx: c) }
    }
    func findSlots() {
        slotState = .searching
        if slotTask == nil { prefetchSlots() }
        let t = slotTask
        Task { @MainActor in
            if let p = await t?.value { slots = p; slotState = .ready; GoogleCal.prewarm() }   // Eintragen startet dann ohne Wartezeit
            else {
                slotTask = nil   // „Nochmal“ sucht frisch
                slotState = .failed(T("Keine freien Slots gefunden – ist der Google Kalender in Claude Code verbunden?",
                                      "No free slots found – is Google Calendar connected in Claude Code?"))
            }
        }
    }
    func book(_ slot: SlotProposal.Slot) {
        guard let p = slots else { return }
        slotState = .creating(slot)
        Task { @MainActor in
            let r = await GoogleCal.create(title: p.title, start: slot.start, end: slot.end, location: p.location,
                                           notes: T("Aus dieser Nachricht: ", "From this message: ") + String(ctx.text.prefix(200)),
                                           attendee: p.invite ? p.email : "", meet: p.meet)
            if let err = r.error { slotState = .failed(err) } else { savedLink = r.link; slotState = .created(slot) }
        }
    }
    private var replay = ""          // Verlauf, der nach Wiederöffnen einmal mitgeschickt wird
    func prepareResume() {
        guard Settings.apiKey == nil, cliTurns > 0 else { return }
        cli.stop(); cli = ClaudeCLI(); cliTurns = 0; agentMode = false
        replay = transcript
    }

    init(ctx: CaptureContext) {
        self.ctx = ctx
        let sig = ctx.signals
        // Vorschläge stehen sofort fest: vorab beim Hovern von Claude gewählt, sonst aus dem Regel-Katalog.
        suggestions = Brain.personalize(Prefetch.result(bundle: ctx.bundleID, rect: ctx.rect) ?? Prefetch.pinSlider(Catalog.rank(sig), sig),
                                        ctx: ctx, signals: sig)
        Verlauf.merken(ctx: ctx, signals: sig, chips: suggestions)
        ClaudeCLI.prewarm(agent: false)                                      // fast jeder Klick ist ein Chat
        if suggestions.contains(where: \.isSkill) { ClaudeCLI.prewarm(agent: true) }   // Skill-Start ist der langsamste
        if suggestions.contains(where: { $0.kind == .slots }) { prefetchSlots() }
        else if suggestions.contains(where: { $0.kind == .event }) { GoogleCal.prewarm() }
    }

    func stop() { cli.stop() }

    /// Klick auf einen Vorschlag. Gibt true zurück, wenn das Pop-up zugehen soll (Skill läuft woanders).
    /// Text-Umschreiben in einem eigenen Textfeld: Ergebnis landet nach der Antwort direkt an der Stelle.
    @Published var autoInsert = false
    static let rewriteIDs: Set<String> = ["improve", "shorter", "translate"]

    func run(_ a: QuickAction) -> Bool {
        Brain.record(a, ctx: ctx)
        autoInsert = (Self.rewriteIDs.contains(a.id) || a.id.hasPrefix("custom:")) && Inserter.canReplace(ctx)
        if a.kind == .event { makeDraft(.event); return false }
        if a.kind == .reminder { makeDraft(.reminder); return false }
        if a.kind == .slots { findSlots(); return false }
        if case .native(let what) = a.kind {
            Task { @MainActor in
                let r = await NativeActions.perform(what, ctx: ctx, title: a.title)
                msgs.append(Msg(role: r.ok ? "done" : "error", text: r.text, link: r.link))
            }
            return false
        }
        if case .skill(let name) = a.kind {
            // Jeder Skill bekommt seinen eigenen, neuen Chat in der Claude-App.
            if ClaudeHandoff.openSkill(ctx: ctx, skill: name, task: a.prompt) { return true }
            guard ClaudeCLI.path != nil else {
                msgs.append(Msg(role: "error", text: T("Skills laufen über Claude Code – das ist hier nicht installiert.", "Skills run via Claude Code, which isn’t installed here."))); return false
            }
            // Skill direkt im Pop-up: ab jetzt spricht der Chat mit einer Claude-Code-Sitzung mit Skills + Werkzeugen.
            cli.stop()
            cli = ClaudeCLI(agent: true)
            cli.onTool = { [weak self] name in self?.activity = ClaudeCLI.prettyTool(name) }
            agentMode = true
            cliTurns = 0
            send("Nutze den Skill „\(name)“ (über das Skill-Tool). Auftrag: \(a.prompt)", display: "✦ \(a.title)")
            return false
        }
        send(a.prompt, display: a.title)
        return false
    }

    /// Knöpfe für Claudes Rückfrage (erste = direkte Antwort). Leer, wenn Claude nichts gefragt hat.
    @Published var replies: [String] = []

    /// Trennt die »»-Zeile ab. Fragt Claude ohne Knöpfe, gibt es mindestens „Ja, gerne“.
    nonisolated static func splitReplies(_ text: String) -> (body: String, replies: [String]) {
        guard let r = text.range(of: "»»") else {
            let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return (text, body.hasSuffix("?") ? [T("Ja, gerne", "Yes, please")] : [])
        }
        let body = String(text[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let replies = text[r.upperBound...].split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return (body, Array(replies.prefix(3)))
    }

    /// Limit-Meldungen von Claude verständlich auf Deutsch.
    nonisolated static func friendly(_ raw: String) -> String {
        let l = raw.lowercased()
        guard l.contains("limit") && (l.contains("you've hit") || l.contains("you have hit") || l.contains("usage") || l.contains("spend")) else { return raw }
        var t = T("Dein Claude-Konto hat gerade sein Nutzungslimit erreicht – das ist kein Fehler von Simsala.", "Your Claude account has reached its usage limit – this isn’t a Simsala error.")
        if let r = raw.range(of: "resets ") {
            let when = raw[r.upperBound...].split(separator: "·").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if !when.isEmpty { t += T(" Es setzt sich zurück: \(when).", " It resets: \(when).") }
        }
        return t + T(" Mehr Kontingent: claude.ai → Einstellungen → Nutzung.", " More usage: claude.ai → Settings → Usage.")
    }

    private func finishAnswer(_ idx: Int) {
        guard msgs.indices.contains(idx), msgs[idx].role == "assistant" else { return }
        if msgs[idx].text.lowercased().hasPrefix("you've hit your") {
            msgs[idx] = Msg(role: "error", text: Self.friendly(msgs[idx].text)); return
        }
        let (body, r) = Self.splitReplies(msgs[idx].text)
        msgs[idx].text = body
        replies = r
        ChatArchiv.merken(id: archivID, ctx: ctx, msgs: msgs.map { ($0.role, $0.text) })
        if urteil != nil { bewerten() }
    }
    private let archivID = UUID().uuidString

    func send(_ raw: String, display: String? = nil) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        replies = []
        msgs.append(Msg(role: "user", text: display ?? q))
        let key = Settings.apiKey

        var content: [[String: Any]] = []
        let first = key == nil ? cliTurns == 0 : history.isEmpty
        if first {
            if let img = ctx.selectionImage, let b64 = Capturer.jpegBase64(img) {
                content.append(["type": "text", "text": "Bild 1 – die Auswahl:"])
                content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]])
            }
            if let img = ctx.windowImage, let b64 = Capturer.jpegBase64(img) {
                content.append(["type": "text", "text": "Bild 2 – das ganze Fenster als Umfeld:"])
                content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]])
            }
            let prev = replay.isEmpty ? "" : "\n\nBisheriger Verlauf:\n\(replay)"
            replay = ""
            content.append(["type": "text", "text": "\(ctx.contextBlock)\(prev)\n\nFrage: \(q)"])
        } else {
            content.append(["type": "text", "text": q])
        }
        msgs.append(Msg(role: "assistant", text: ""))
        let idx = msgs.count - 1
        busy = true

        guard let key else {
            // Kein API-Key: über das lokale Claude Code mit deinem Claude-Abo.
            cli.send(content: content, onText: { [weak self] t in
                self?.activity = nil
                self?.msgs[idx].text += t
            }, onDone: { [weak self] err in
                guard let self else { return }
                self.busy = false
                self.activity = nil
                if let err {
                    self.msgs[idx] = Msg(role: "error", text: Self.friendly(err))
                    self.cliTurns = 0
                    self.cli.stop()
                } else {
                    self.cliTurns += 1
                    self.finishAnswer(idx)
                }
            })
            return
        }
        history.append(["role": "user", "content": content])

        Task { @MainActor in
            defer { busy = false }
            do {
                let result = try await ClaudeAPI.stream(history: history, apiKey: key) { [weak self] t in
                    Task { @MainActor in self?.msgs[idx].text += t }
                }
                if result.stopReason == "refusal" {
                    history.removeLast()
                    msgs[idx].text += (msgs[idx].text.isEmpty ? "" : "\n\n") + T("_Claude hat diese Anfrage abgelehnt._", "_Claude declined this request._")
                } else {
                    history.append(["role": "assistant", "content": result.blocks])
                    if result.stopReason == "max_tokens" { msgs[idx].text += " …" }
                    try? await Task.sleep(nanoseconds: 50_000_000)   // letzte Textstücke ankommen lassen
                    finishAnswer(idx)
                }
            } catch {
                history.removeLast()
                msgs[idx] = Msg(role: "error", text: Self.friendly(error.localizedDescription))
            }
        }
    }

    var transcript: String {
        msgs.filter { $0.role != "error" }
            .map { ($0.role == "user" ? "Ich: " : "Claude: ") + $0.text }
            .joined(separator: "\n\n")
    }
}

// MARK: - Übergabe an einen neuen Chat in der Claude-App

enum ClaudeHandoff {
    /// Übergibt die Auswahl an einen neuen Chat in der Claude-App: Screenshot als Bild, der ausgelesene
    /// Kontext (und der bisherige Pop-up-Verlauf) als angehängte Datei „Kontext.md“ – also nicht als
    /// sichtbarer Text im Eingabefeld. Sichtbar ist nur deine Frage.
    /// `done(nil)` = alles steht im neuen Chat. `done(Hinweis)` = hat nicht geklappt, Frage liegt in der Zwischenablage.
    static func open(ctx: CaptureContext, transcript: String, draft: String, done: @escaping @Sendable (String?) -> Void) {
        var md = T("# Kontext von meinem Bildschirm (Simsala)", "# Context from my screen (Simsala)") + "\n\n\(ctx.contextBlock)\n"
        if !transcript.isEmpty { md += T("\n## Bisheriger Verlauf", "\n## Conversation so far") + "\n\n\(transcript)\n" }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ClaudePointer-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ctxFile = dir.appendingPathComponent("Kontext.md")
        try? md.write(to: ctxFile, atomically: true, encoding: .utf8)
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)

        let pb = NSPasteboard.general
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ClaudeApp.bundle) else {
            pb.clearContents(); pb.setString(md + (question.isEmpty ? "" : "\n\n\(question)"), forType: .string)
            NSWorkspace.shared.open(URL(string: "https://claude.ai/new")!)
            done(nil)
            return
        }
        // Jedes Mal ein frischer Chat per Deep Link. Jeder Schritt wartet, bis die Claude-App wirklich bereit ist
        // (Fenster vorne, Eingabefeld fokussiert) – keine festen Wartezeiten. Bricht ab, wenn du währenddessen
        // in eine andere App wechselst. Abgeschickt wird nicht – das machst du selbst.
        let text = question.isEmpty
            ? (transcript.isEmpty ? T("Schau dir diese Auswahl an und erklär mir kurz, was ich hier sehe.", "Look at this selection and briefly explain what I’m seeing.") : T("Lass uns hier weitermachen.", "Let’s continue here."))
            : question
        let bundle = ClaudeApp.bundle
        let savedClip = pb.string(forType: .string)
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open([ClaudeApp.newChat],
                                withApplicationAt: appURL, configuration: cfg) { _, _ in
            Task { @MainActor in
                func claudeFront() -> Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle }
                func focusedInput() -> AXUIElement? {
                    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return nil }
                    let ax = AXUIElementCreateApplication(app.processIdentifier)
                    guard let f = AX.element(ax, kAXFocusedUIElementAttribute) else { return nil }
                    return ClaudeApp.inputRoles.contains(AX.role(f)) ? f : nil
                }
                func wait(_ secs: Double, _ cond: () -> Bool) async -> Bool {
                    let end = Date().addingTimeInterval(secs)
                    while Date() < end { if cond() { return true }; try? await Task.sleep(nanoseconds: 100_000_000) }
                    return cond()
                }
                func fail() {
                    pb.clearContents(); pb.setString(text, forType: .string)
                    done(T("Die Claude-App hat nicht wie erwartet reagiert. Deine Frage liegt in der Zwischenablage – in Claude einfach ⌘V.", "The Claude app didn’t respond as expected. Your question is on the clipboard – just press ⌘V in Claude."))
                }
                // 1. Claude vorne + Eingabefeld des neuen Chats fokussiert
                guard await wait(8, { claudeFront() && focusedInput() != nil }) else { return fail() }
                try? await Task.sleep(nanoseconds: 250_000_000)
                // 2. evtl. alten Entwurfstext leeren
                key(CGKeyCode(kVK_ANSI_A)); plain(CGKeyCode(kVK_Delete))
                // 3. Screenshot + Kontext-Datei anhängen
                if let img = ctx.selectionImage {
                    guard claudeFront() else { return fail() }
                    pb.clearContents(); pb.writeObjects([NSImage(cgImage: img, size: .zero)])
                    key(CGKeyCode(kVK_ANSI_V))
                    try? await Task.sleep(nanoseconds: 450_000_000)
                }
                guard claudeFront() else { return fail() }
                pb.clearContents(); pb.writeObjects([ctxFile as NSURL])
                key(CGKeyCode(kVK_ANSI_V))
                try? await Task.sleep(nanoseconds: 450_000_000)
                // 4. Frage einfügen und prüfen, dass sie wirklich im Eingabefeld steht
                guard claudeFront() else { return fail() }
                pb.clearContents(); pb.setString(text, forType: .string)
                key(CGKeyCode(kVK_ANSI_V))
                let probe = String(text.prefix(20))
                guard await wait(3, { (focusedInput().flatMap { AX.string($0, kAXValueAttribute) } ?? "").contains(probe) })
                else { return fail() }
                // 5. Nicht abschicken – du prüfst und sendest selbst. Zwischenablage wiederherstellen.
                try? await Task.sleep(nanoseconds: 400_000_000)
                pb.clearContents()
                if let savedClip { pb.setString(savedClip, forType: .string) }
                done(nil)
            }
        }
    }

    /// Skill in einem NEUEN Claude-Code-Chat der Claude-App starten (dort sind deine Skills, Connectoren, Werkzeuge).
    /// Gibt false zurück, wenn die Claude-App fehlt – dann läuft der Skill im Pop-up.
    static func openSkill(ctx: CaptureContext, skill: String, task: String) -> Bool {
        let bundle = ClaudeApp.bundle
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return false }
        let prompt = T("Nutze den Skill „\(skill)“. Auftrag: \(task)", "Use the skill “\(skill)”. Task: \(task)") + "\n\n" + String(ctx.contextBlock.prefix(3500))
        var c = URLComponents(); c.scheme = "claude"; c.host = "code"; c.path = "/new"
        c.queryItems = [URLQueryItem(name: "q", value: prompt), URLQueryItem(name: "folder", value: NSHomeDirectory())]
        guard let url = c.url else { return false }
        let pb = NSPasteboard.general
        let savedClip = pb.string(forType: .string)
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: cfg) { _, _ in
            Task { @MainActor in
                func front() -> Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle }
                func input() -> AXUIElement? {
                    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first,
                          let f = AX.element(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute),
                          ClaudeApp.inputRoles.contains(AX.role(f)) else { return nil }
                    return f
                }
                let probe = String(task.prefix(15))
                let end = Date().addingTimeInterval(10)
                // warten, bis der neue Chat offen ist und der Auftrag im Eingabefeld steht
                while Date() < end {
                    if front(), let i = input(), (AX.string(i, kAXValueAttribute) ?? "").contains(probe) { break }
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
                guard front(), input() != nil else { NSSound.beep(); return }
                if let img = ctx.selectionImage {                    // Screenshot dazu
                    pb.clearContents(); pb.writeObjects([NSImage(cgImage: img, size: .zero)])
                    key(CGKeyCode(kVK_ANSI_V))
                    try? await Task.sleep(nanoseconds: 1_300_000_000)
                }
                guard front() else { NSSound.beep(); return }
                plain(CGKeyCode(kVK_Return))                          // abschicken
                try? await Task.sleep(nanoseconds: 400_000_000)
                pb.clearContents(); if let savedClip { pb.setString(savedClip, forType: .string) }
            }
        }
        return true
    }

    private static func plain(_ code: CGKeyCode) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap)
        }
    }

    private static func key(_ code: CGKeyCode) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Chat-UI

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

struct OuterHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
struct ContentHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct MessageRow: View {
    let msg: ChatSession.Msg
    let busy: Bool
    var icon: NSImage? = nil

    var body: some View {
        switch msg.role {
        case "user":
            HStack(alignment: .bottom, spacing: 6) {
                Spacer(minLength: 40)
                if let icon {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 18, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .padding(.bottom, 4)
                }
                Text(msg.text)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(claudeOrangeUI.opacity(0.9), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
            }
        case "error":
            Label(msg.text, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .font(.callout)
        case "done":
            HStack(spacing: 8) {
                Label(msg.text, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).font(.callout)
                if let u = msg.link {
                    Button(T("Öffnen", "Open")) { NSWorkspace.shared.open(u) }.buttonStyle(.link).font(.callout)
                }
                Spacer(minLength: 0)
            }
        default:
            if msg.text.isEmpty && busy {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(T("Claude schaut sich das an …", "Claude is taking a look …")).foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 0) {
                    Text(markdown(ChatSession.splitReplies(msg.text).body))
                        .textSelection(.enabled)
                        .padding(.horizontal, 11).padding(.vertical, 8)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Spacer(minLength: 24)
                }
                    .contextMenu {
                        Button(T("Kopieren", "Copy")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(msg.text, forType: .string)
                        }
                    }
            }
        }
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

@MainActor
final class ChatUIState: ObservableObject {
    @Published var input = ""
    @Published var contentH: CGFloat = 0
    @Published var hoveredChip: String?
    @Published var undo: Inserter.Undo?
    @Published var inserted = false
    @Published var noteURL: URL?
    let dictation = Dictation()
}

/// Kürzt Chip-Titel, bis alle in eine Zeile der Kachel passen (436 pt).
enum ChipFit {
    static let room: CGFloat = 436
    static func width(_ t: String, bold: Bool) -> CGFloat {
        let f = NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: bold ? .semibold : .regular)
        return ceil((t as NSString).size(withAttributes: [.font: f]).width)
    }
    static func titles(_ list: [String], extra: CGFloat, bold: Bool = false) -> [String] {
        var t = list
        func total() -> CGFloat { t.reduce(0) { $0 + width($1, bold: bold) + extra } + CGFloat(max(t.count - 1, 0)) * 6 }
        var guardN = 0
        while total() > room, guardN < 80 {
            guardN += 1
            guard let i = t.indices.max(by: { width(t[$0], bold: bold) < width(t[$1], bold: bold) }) else { break }
            let words = t[i].split(separator: " ")
            if words.count > 1 { t[i] = words.dropLast().joined(separator: " ") }        // erst ganze Wörter weg
            else if t[i].count > 4 { t[i] = String(t[i].dropLast(2)) + "…" }          // dann Buchstaben
            else { break }
        }
        return t
    }
    static func actions(_ list: [QuickAction]) -> [QuickAction] {
        let short = titles(list.map(\.title), extra: 39)   // Icon + Abstand + Polster
        return zip(list, short).map { a, t in var a = a; a.title = t; return a }
    }
}

struct ChatView: View {
    @ObservedObject var session: ChatSession
    @ObservedObject var ui: ChatUIState
    @ObservedObject var dictation: Dictation
    var onClose: () -> Void
    var onMinimize: () -> Void = {}
    var onOpenInClaude: (String) -> Void
    var onHeight: (CGFloat) -> Void

    @FocusState private var focused: Bool
    private var input: String { ui.input }


    var body: some View {
        let compact = session.msgs.isEmpty && session.draftState == .none
        return VStack(alignment: .leading, spacing: 0) {
            if compact {
                // Wie bei Grok: erst nur eine schmale Eingabezeile, die Kachel wächst mit der Antwort.
                inputRow.padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 6)
            } else {
                header.padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 6)
                    .background(WindowDragArea())   // nur oben ziehen
            }

            if session.slotState != .none {
                slotCard.padding(.horizontal, 12).padding(.bottom, 8)
            } else if session.draftState != .none {
                draftCard.padding(.horizontal, 12).padding(.bottom, 8)
            } else if session.msgs.isEmpty {
                // Chips nie abschneiden: passen nicht alle in eine Zeile, bricht der dritte in die nächste um.
                // Immer eine Zeile: zu lange Titel werden gekürzt, nie umgebrochen.
                chipRow(ChipFit.actions(session.suggestions))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            } else {
                Divider().opacity(0.5)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(session.msgs) { MessageRow(msg: $0, busy: session.busy, icon: session.ctx.sourceIcon) }
                            if !session.busy, let last = session.msgs.last, last.role == "assistant", !last.text.isEmpty {
                                // Fragt Claude zurück, zählen nur die Antwort-Knöpfe.
                                if session.replies.isEmpty { answerActions(last) } else { replyChips }
                            }
                            if let act = session.activity {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text(act).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding(12)
                        .background(GeometryReader { g in Color.clear.preference(key: ContentHeight.self, value: g.size.height) })
                    }
                    .frame(height: min(max(ui.contentH, 44), 380))
                    .onChange(of: session.msgs.last?.text) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
                    .onChange(of: session.msgs.count) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
                    .onChange(of: session.activity) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
                }
                Divider().opacity(0.5)
            }

            if let st = dictation.status {
                Text(st).font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.top, 6)
            }
            if !compact { inputRow.padding(10) }
        }
        .background(compact ? AnyView(WindowDragArea()) : AnyView(Color.clear))
        .onPreferenceChange(ContentHeight.self) { ui.contentH = $0 }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(GlassCard())
        .background(GeometryReader { g in Color.clear.preference(key: OuterHeight.self, value: g.size.height) })
        .onPreferenceChange(OuterHeight.self) { onHeight($0) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: session.busy) { _, now in
            // Umschreiben im eigenen Textfeld: fertigen Text gleich einsetzen (Rückgängig bleibt im Pop-up).
            guard !now, session.autoInsert, let last = session.msgs.last, last.role == "assistant", !last.text.isEmpty else { return }
            session.autoInsert = false
            ui.undo = Inserter.insert(last.text, ctx: session.ctx); ui.inserted = true
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true }
            dictation.onText = { t in ui.input = t }
            dictation.onFinish = { _ in submit() }
            dictation.onDone = { focused = true }   // Text bleibt stehen – Senden mit ↩︎
        }
    }

    /// Kopfzeile wie bei Grok: X links, worum es geht in der Mitte, „···“ rechts (Minimieren, In Claude öffnen, Notiz).
    private var header: some View {
        ZStack {
            VStack(spacing: 1) {
                let place = SourceIcon.prettyPlace(Brain.place(session.ctx))
                Text(place).font(.callout.weight(.semibold)).lineLimit(1)
                Text(SourceIcon.withoutPlace(session.ctx.label, place: place)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 96)
            HStack {
                roundButton("hdr-close", "xmark", help: T("Schließen (esc)", "Close (esc)"), action: onClose)
                Spacer()
                roundButton("hdr-good", session.urteil == "gut" ? "hand.thumbsup.fill" : "hand.thumbsup",
                            help: T("Passt – gut so", "Good as is")) { session.bewerten("gut") }
                roundButton("hdr-bad", session.urteil == "schlecht" ? "hand.thumbsdown.fill" : "hand.thumbsdown",
                            help: T("Passt nicht – sag kurz, was du erwartet hättest", "Not right – tell what you expected")) {
                    session.bewerten("schlecht"); session.kommentarOffen = true
                }
                .popover(isPresented: $session.kommentarOffen, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(T("Was hättest du erwartet?", "What did you expect?")).font(.callout.weight(.semibold))
                        TextField(T("z. B. Slider-Builder fehlte, Leo fehlt bei den Teilnehmern …", "e.g. a suggestion was missing …"),
                                  text: $session.kommentar, axis: .vertical)
                            .lineLimit(3...6).textFieldStyle(.roundedBorder).frame(width: 280)
                            .onSubmit { session.bewerten(); session.kommentarOffen = false }
                        HStack {
                            Spacer()
                            Button(T("Ohne Text", "Skip")) { session.kommentarOffen = false }
                            Button(T("Senden", "Send")) { session.bewerten(); session.kommentarOffen = false }.keyboardShortcut(.defaultAction)
                        }
                    }.padding(12)
                }
                Menu {
                    Button(T("Minimieren – läuft weiter", "Minimize – keeps running"), systemImage: "minus", action: onMinimize)
                    Button(T("In Claude öffnen", "Open in Claude"), systemImage: "arrow.up.forward.app") { onOpenInClaude(input) }
                    if !session.msgs.isEmpty {
                        if let u = ui.noteURL {
                            Button(T("Notiz öffnen", "Open note"), systemImage: "note.text") { NSWorkspace.shared.open(u) }
                        } else {
                            Button(T("Als Notiz speichern", "Save as note"), systemImage: "square.and.arrow.down") {
                                ui.noteURL = NoteSaver.save(ctx: session.ctx, transcript: session.transcript)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.callout.weight(.bold))
                        .frame(width: 26, height: 26)
                        .foregroundStyle(ui.hoveredChip == "hdr-more" ? Color.primary : Color.secondary)
                        .background(ui.hoveredChip == "hdr-more" ? Color.primary.opacity(0.1) : Color.clear, in: Circle())
                        .contentShape(Circle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .onHover { hoverHeader("hdr-more", $0) }
            }
        }
    }

    private func roundButton(_ id: String, _ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.caption.weight(.bold))
                .frame(width: 26, height: 26)
                .foregroundStyle(ui.hoveredChip == id ? Color.primary : Color.secondary)
                .background(ui.hoveredChip == id ? Color.primary.opacity(0.1) : Color.clear, in: Circle())
                .contentShape(Circle())
                .animation(.easeOut(duration: 0.12), value: ui.hoveredChip)
        }
        .buttonStyle(.plain)
        .onHover { hoverHeader(id, $0) }
        .help(help)
    }

    private var inputRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if session.ctx.thumbs.isEmpty {
                Image(systemName: "sparkle").foregroundStyle(claudeOrangeUI).padding(.bottom, 3)
            } else {
                ThumbStack(images: session.ctx.thumbs).padding(.bottom, 1)
            }
            TextField(session.msgs.isEmpty ? T("Frag Simsala …", "Ask Simsala …") : T("Nachfrage …", "Follow-up …"), text: $ui.input, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...5)
                .focused($focused)
                .onSubmit(submit)
                .onExitCommand(perform: onClose)
            Button { dictation.toggle() } label: {
                Image(systemName: dictation.listening ? "waveform" : "mic")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(dictation.listening ? Color.white : (ui.hoveredChip == "mic" ? claudeOrangeUI : Color.secondary))
                    .frame(width: 24, height: 24)
                    .background(dictation.listening ? AnyShapeStyle(claudeOrangeUI) : AnyShapeStyle(ui.hoveredChip == "mic" ? claudeOrangeUI.opacity(0.14) : Color.clear), in: Circle())
                    .scaleEffect(dictation.listening ? 1 + dictation.level * 0.25 : 1)
                    .animation(.easeOut(duration: 0.1), value: dictation.level)
            }
            .buttonStyle(.plain)
            .onHover { hoverHeader("mic", $0) }
            .help(dictation.listening ? T("Zuhören … (Klick = fertig)", "Listening … (click to finish)") : T("Sprechen statt tippen", "Dictate instead of typing"))
            Button(action: submit) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(input.isEmpty || session.busy ? Color.gray.opacity(0.5) : claudeOrangeUI, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(input.isEmpty || session.busy)
        }
    }

    /// Karte für Termin/Aufgabe: prüfen, anpassen, mit einem Klick eintragen.
    @ViewBuilder private var draftCard: some View {
        let isEvent = session.draft?.kind == .event
        VStack(alignment: .leading, spacing: 8) {
            switch session.draftState {
            case .reading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(T("Lese Datum und Details …", "Reading date and details …")).foregroundStyle(.secondary)
                }
            case .saved:
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(isEvent ? T("Im Google Kalender eingetragen", "Added to Google Calendar") : T("Als Erinnerung gespeichert", "Saved as reminder")).font(.callout.weight(.semibold))
                        Text(session.draft.map { "\($0.title) · \(Self.when($0))" } ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    miniButton("openapp", isEvent ? T("Termin öffnen", "Open event") : T("Erinnerungen öffnen", "Open Reminders"), "arrow.up.right", accent: true) {
                        ResultMaker.openApp(isEvent ? .event : .reminder, link: session.savedLink)
                    }
                }
            default:
                if let d = session.draft {
                    HStack(spacing: 6) {
                        Image(systemName: isEvent ? "calendar.badge.plus" : "checklist").foregroundStyle(claudeOrangeUI)
                        TextField(T("Titel", "Title"), text: Binding(get: { session.draft?.title ?? "" }, set: { session.draft?.title = $0 }))
                            .textFieldStyle(.plain).font(.callout.weight(.semibold))
                    }
                    HStack(spacing: 8) {
                        DatePicker("", selection: Binding(get: { d.start }, set: { new in
                            let dur = (session.draft?.end ?? new).timeIntervalSince(session.draft?.start ?? new)
                            session.draft?.start = new; session.draft?.end = new.addingTimeInterval(max(dur, 900))
                        }), displayedComponents: d.hasTime && !d.allDay ? [.date, .hourAndMinute] : [.date])
                            .labelsHidden().datePickerStyle(.field)
                        if isEvent && d.hasTime && !d.allDay {
                            Text(T("bis", "to")).foregroundStyle(.secondary).font(.caption)
                            DatePicker("", selection: Binding(get: { d.end }, set: { session.draft?.end = $0 }),
                                       displayedComponents: [.hourAndMinute])
                                .labelsHidden().datePickerStyle(.field)
                        }
                        Toggle(isEvent ? T("ganztägig", "all-day") : T("ohne Uhrzeit", "no time"), isOn: Binding(
                            get: { isEvent ? d.allDay : !d.hasTime },
                            set: { v in if isEvent { session.draft?.allDay = v } else { session.draft?.hasTime = !v } }))
                            .toggleStyle(.checkbox).font(.caption)
                    }
                    if isEvent {
                        TextField(T("Ort (optional)", "Location (optional)"), text: Binding(get: { session.draft?.location ?? "" }, set: { session.draft?.location = $0 }))
                            .textFieldStyle(.plain).font(.caption).foregroundStyle(.secondary)
                    }
                    if case .failed(let msg) = session.draftState {
                        Text(msg).font(.caption).foregroundStyle(.red)
                    }
                    HStack {
                        miniButton("draftcancel", T("Abbrechen", "Cancel"), "xmark") { session.draft = nil; session.draftState = .none }
                        Spacer()
                        Button { session.saveDraft() } label: {
                            Label(isEvent ? T("In Google Kalender", "Add to Google Calendar") : T("Erinnerung speichern", "Save reminder"),
                                  systemImage: session.draftState == .saving ? "hourglass" : "checkmark")
                                .font(.callout.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .foregroundStyle(.white)
                                .background(claudeOrangeUI.opacity(ui.hoveredChip == "draftsave" ? 1 : 0.9), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .onHover { hoverHeader("draftsave", $0) }
                        .disabled(session.draftState == .saving)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    static func slotText(_ s: SlotProposal.Slot) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: L10n.isGerman ? "de_DE" : "en_US")
        f.dateFormat = L10n.isGerman ? "EEE d. MMM, HH:mm" : "EEE, MMM d, h:mm a"
        let t = DateFormatter(); t.dateFormat = L10n.isGerman ? "HH:mm" : "h:mm a"
        return f.string(from: s.start) + "–" + t.string(from: s.end)
    }

    /// Karte „Termin finden“: 3 Slots, in denen beide frei sind – ein Klick legt den Termin im Google Kalender an.
    @ViewBuilder private var slotCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch session.slotState {
            case .searching:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(T("Suche gemeinsame freie Zeiten im Google Kalender …", "Finding shared free time in Google Calendar …")).foregroundStyle(.secondary)
                }
            case .failed(let msg):
                Text(msg).font(.caption).foregroundStyle(.red)
                HStack {
                    miniButton("slotclose", T("Schließen", "Close"), "xmark") { session.slotState = .none; session.slots = nil }
                    Spacer()
                    miniButton("slotretry", T("Nochmal", "Retry"), "arrow.clockwise", accent: true) { session.findSlots() }
                }
            case .created(let slot):
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(T("Im Google Kalender eingetragen", "Added to Google Calendar")).font(.callout.weight(.semibold))
                        Text("\(session.slots?.title ?? "") · \(Self.slotText(slot))"
                             + ((session.slots?.invite ?? false) ? T(" · Einladung an ", " · invite sent to ") + (session.slots?.person.isEmpty == false ? session.slots!.person : session.slots!.email) : ""))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    miniButton("slotopen", T("Termin öffnen", "Open event"), "arrow.up.right", accent: true) {
                        ResultMaker.openApp(.event, link: session.savedLink)
                    }
                }
            default:
                if let p = session.slots {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar.badge.clock").foregroundStyle(claudeOrangeUI)
                        TextField(T("Titel", "Title"), text: Binding(get: { session.slots?.title ?? "" }, set: { session.slots?.title = $0 }))
                            .textFieldStyle(.plain).font(.callout.weight(.semibold))
                    }
                    Text(p.bothChecked
                         ? T("Du und \(p.person.isEmpty ? "die andere Person" : p.person) seid frei:", "You and \(p.person.isEmpty ? "the other person" : p.person) are both free:")
                         : T("Deine freien Zeiten (Kalender von \(p.person.isEmpty ? "der anderen Person" : p.person) nicht einsehbar):",
                             "Your free times (\(p.person.isEmpty ? "the other person's" : p.person + "'s") calendar isn't visible):"))
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(p.slots, id: \.self) { slot in
                        let busy = session.slotState == .creating(slot)
                        Button { session.book(slot) } label: {
                            HStack {
                                Image(systemName: busy ? "hourglass" : "clock")
                                Text(Self.slotText(slot)).font(.callout.weight(.medium))
                                Spacer()
                                Text(busy ? T("Lege an …", "Creating …") : T("Eintragen", "Book")).font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .foregroundStyle(ui.hoveredChip == "slot\(slot.start)" ? claudeOrangeUI : Color.primary)
                            .background(Color.primary.opacity(ui.hoveredChip == "slot\(slot.start)" ? 0.1 : 0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hoverHeader("slot\(slot.start)", $0) }
                        .disabled(session.slotState != .ready)
                    }
                    HStack(spacing: 10) {
                        if !p.email.isEmpty {
                            Toggle(T("Einladung an \(p.person.isEmpty ? p.email : p.person)", "Invite \(p.person.isEmpty ? p.email : p.person)"),
                                   isOn: Binding(get: { session.slots?.invite ?? false }, set: { session.slots?.invite = $0 }))
                                .toggleStyle(.checkbox).font(.caption)
                        }
                        Toggle("Google Meet", isOn: Binding(get: { session.slots?.meet ?? false }, set: { session.slots?.meet = $0 }))
                            .toggleStyle(.checkbox).font(.caption)
                        Spacer()
                        miniButton("slotcancel", T("Abbrechen", "Cancel"), "xmark") { session.slotState = .none; session.slots = nil }
                    }
                    TextField(T("Ort (optional, sonst online)", "Location (optional, otherwise online)"),
                              text: Binding(get: { session.slots?.location ?? "" }, set: { session.slots?.location = $0 }))
                        .textFieldStyle(.plain).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    static func when(_ d: EventDraft) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: L10n.isGerman ? "de_DE" : "en_US")
        f.dateFormat = L10n.isGerman
            ? (d.hasTime && !d.allDay ? "EEE d. MMM, HH:mm" : "EEE d. MMM")
            : (d.hasTime && !d.allDay ? "EEE, MMM d, h:mm a" : "EEE, MMM d")
        return f.string(from: d.start)
    }

    private func chipRow(_ list: [QuickAction]) -> some View {
        HStack(spacing: 6) {
                    ForEach(list) { a in
                        let hover = ui.hoveredChip == a.id
                        let orange = Color(red: 0.85, green: 0.47, blue: 0.34)
                        Button { if session.run(a) { onClose() } } label: {
                            HStack(spacing: 5) {
                                Image(systemName: a.icon).font(.caption.weight(.semibold))
                                Text(a.title).lineLimit(1).fixedSize()
                            }
                            .font(.callout)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .foregroundStyle(a.isSkill ? Color.white : (hover ? orange : Color.primary))
                            .background(
                                a.isSkill ? AnyShapeStyle(orange.opacity(hover ? 1 : 0.88))
                                          : AnyShapeStyle(hover ? orange.opacity(0.16) : Color.primary.opacity(0.07)),
                                in: Capsule())
                            .overlay(Capsule().strokeBorder(hover ? orange.opacity(0.55) : .clear, lineWidth: 1))
                            .shadow(color: .black.opacity(hover ? 0.12 : 0), radius: 3, y: 1)
                            .scaleEffect(hover ? 1.04 : 1)
                            .animation(.easeOut(duration: 0.12), value: hover)
                        }
                        .buttonStyle(.plain)
                        .onHover { inside in
                            if inside { ui.hoveredChip = a.id; NSCursor.pointingHand.set() }
                            else if ui.hoveredChip == a.id { ui.hoveredChip = nil; NSCursor.arrow.set() }
                        }
                        .help(a.isSkill ? T("Startet den Skill hier im Chat", "Runs the skill here in the chat") : a.prompt)
                    }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// Knöpfe unter der Antwort: Einsetzen · Mehr · Kopieren (Notiz steckt im „···“-Menü) – plus Ergebnis-Links als Karten.
    /// Antworten auf Claudes Rückfrage – die erste (direkte Antwort) orange hervorgehoben.
    private var replyChips: some View {
        let list = Array(session.replies.enumerated())
        func chip(_ i: Int, _ t: String) -> some View {
            let id = "reply\(i)", hot = ui.hoveredChip == id
            return Button { session.send(t) } label: {
                Text(t).font(.callout.weight(i == 0 ? .semibold : .regular)).fixedSize()
                    .padding(.horizontal, 11).padding(.vertical, 5)
                    .foregroundStyle(i == 0 ? Color.white : Color.primary)
                    .background(i == 0 ? claudeOrangeUI.opacity(hot ? 1 : 0.88) : Color.primary.opacity(hot ? 0.12 : 0.06),
                                in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hoverHeader(id, $0) }
        }
        let fitted = ChipFit.titles(list.map(\.element), extra: 22, bold: true)
        return HStack(spacing: 6) { ForEach(Array(fitted.enumerated()), id: \.offset) { chip($0.offset, $0.element) } }
    }

    private func answerActions(_ m: ChatSession.Msg) -> some View {
        let links = ResultLink.find(in: m.text)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(links) { l in
                Button { NSWorkspace.shared.open(l.url) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: l.icon).foregroundStyle(claudeOrangeUI)
                        Text(l.title).lineLimit(1)
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(ui.hoveredChip == l.url.absoluteString ? claudeOrangeUI.opacity(0.18) : claudeOrangeUI.opacity(0.09),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hoverHeader(l.url.absoluteString, $0) }
            }
            HStack(spacing: 4) {
                if let u = ui.undo {
                    miniButton("undo", T("Rückgängig", "Undo"), "arrow.uturn.backward") { Inserter.undo(u); ui.undo = nil; ui.inserted = false }
                } else {
                    miniButton("insert", ui.inserted ? T("Eingefügt – noch nicht gesendet", "Inserted – not sent yet") : Inserter.target(session.ctx), ui.inserted ? "checkmark" : "text.insert", accent: true) {
                        // Fremde Stelle (Slack-Nachricht …): Kachel weg, damit die Tastatur wirklich bei Slack landet.
                        if !Inserter.canReplace(session.ctx) { onMinimize() }
                        ui.undo = Inserter.insert(m.text, ctx: session.ctx); ui.inserted = true
                    }
                }
                miniButton("more", T("Mehr", "More"), "text.append") { session.send(T("Ausführlicher, bitte.", "More detail, please."), display: T("Mehr", "More")) }
                miniButton("copy", T("Kopieren", "Copy"), "doc.on.doc") {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Inserter.strip(m.text), forType: .string)
                }
            }
        }
    }

    private func miniButton(_ id: String, _ title: String, _ icon: String, accent: Bool = false,
                            _ action: @escaping () -> Void) -> some View {
        let hover = ui.hoveredChip == "btn-" + id
        return Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .foregroundStyle(accent || hover ? claudeOrangeUI : Color.secondary)
                .background(hover ? claudeOrangeUI.opacity(0.14) : Color.primary.opacity(accent ? 0.06 : 0.0), in: Capsule())
                .contentShape(Capsule())
                .animation(.easeOut(duration: 0.12), value: hover)
        }
        .buttonStyle(.plain)
        .onHover { hoverHeader("btn-" + id, $0) }
    }

    private func hoverHeader(_ id: String, _ inside: Bool) {
        if inside { ui.hoveredChip = id; NSCursor.pointingHand.set() }
        else if ui.hoveredChip == id { ui.hoveredChip = nil; NSCursor.arrow.set() }
    }

    private func submit() {
        dictation.stop(send: false)
        let q = ui.input
        ui.input = ""
        Brain.recordTyped(q, ctx: session.ctx)   // jede eigene Eingabe, auch Nachfragen im Chat
        session.send(q)
    }
}

/// Liquid-Glass-Karte (macOS 26+), sonst klassisches Milchglas.
struct GlassCard: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            content
                .background(VisualEffect())
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        }
    }
}

/// Wählt die 3 Vorschläge schon, während die Maus auf einem Element ruht – damit beim Klick sofort die richtigen dastehen.
@MainActor
enum Prefetch {
    private static var cache: [String: [QuickAction]] = [:]
    static var senses: [String: ImageSense.Result] = [:]   // Bilderkennung je Auswahl, auch für den Chat
    static func sense(bundle: String, rect: CGRect) -> ImageSense.Result? { senses[key(bundle, rect)] }
    private static var order: [String] = []
    private static var running: String?
    private static var wanted: Selection?

    static func key(_ bundle: String, _ r: CGRect) -> String {
        "\(bundle)|\(Int(r.minX))|\(Int(r.minY))|\(Int(r.width))|\(Int(r.height))"
    }
    private static func key(_ sel: Selection) -> String {
        let pid = sel.element.map(AX.pid) ?? 0
        return key(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "", sel.rect)
    }
    static func result(bundle: String, rect: CGRect) -> [QuickAction]? { cache[key(bundle, rect)] }
    static func isRunning(bundle: String, rect: CGRect) -> Bool { running == key(bundle, rect) }

    static func request(_ sel: Selection) {
        let k = key(sel)
        if cache[k] != nil || running == k { return }
        wanted = sel
        if running == nil { startNext() }
    }

    private static func startNext() {
        guard let sel = wanted else { return }
        wanted = nil
        let k = key(sel)
        if cache[k] != nil { startNext(); return }
        running = k
        Task { @MainActor in
            var ctx = await CaptureContext.build(sel, images: false)
            if ctx.wantsSense, let img = await Capturer.capture(rect: sel.rect) {
                ctx.sense = await ImageSense.analyze(img)
                senses[k] = ctx.sense
            }
            let sig = ctx.signals
            // Terminwunsch unter dem Zeiger: Claude Code mit Connectoren schon starten (~6 s), damit „Termin finden“ sofort loslegt.
            if sig.wantsMeeting { GoogleCal.prewarm() }
            ClaudeCLI.prewarm(agent: false)
            let smart = await SmartActions.pick(ctx: ctx, signals: sig)
            cache[k] = pinSlider(smart ?? Catalog.rank(sig), sig)
            if cache[k]?.contains(where: \.isSkill) == true { ClaudeCLI.prewarm(agent: true) }
            order.append(k)
            if order.count > 40 { let old = order.removeFirst(); cache[old] = nil; senses[old] = nil }
            running = nil
            QuickComplete.prewarm()
            startNext()
        }
    }

    /// Bei News immer den Slider-Builder anbieten (wenn installiert).
    static func pinSlider(_ list: [QuickAction], _ sig: ContextSignals) -> [QuickAction] {
        return list
    }
}

/// Fläche, an der man das Pop-up wie ein Fenster ziehen kann (nur die Kopfzeile).
struct WindowDragArea: NSViewRepresentable {
    final class V: NSView {
        override func mouseDown(with e: NSEvent) { window?.performDrag(with: e) }
        override var mouseDownCanMoveWindow: Bool { true }
    }
    func makeNSView(context: Context) -> NSView { V() }
    func updateNSView(_ v: NSView, context: Context) {}
}

final class ChatPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    var onEscape: (() -> Void)?
}

/// Bleibt sichtbar, solange die Kachel offen ist: die Markierung (eng um den Text) und der orange Zeiger.
/// Scrollst du, wandert sie mit; ist die Stelle aus dem Fenster gescrollt, blendet sie aus.
@MainActor
final class SelectionMarker {
    private let window: NSWindow
    private let element: AXUIElement?
    private let startFrame: CGRect?          // Element-Rahmen beim Klick (global, oben links)
    private let clip: CGRect?                // sichtbarer Fensterbereich der Quelle
    private let origin: NSPoint
    private let selCG: CGRect
    private var wanted = false
    private var visible = true
    private var scrollMonitor: Any?
    private var followUntil = Date.distantPast
    private var timer: Timer?

    init(ctx: CaptureContext, click: NSPoint) {
        element = ctx.kind == .element ? ctx.element : nil
        startFrame = element.flatMap(AX.frame)
        clip = element.flatMap { AX.raw($0, kAXWindowAttribute) }.flatMap { AX.frame($0 as! AXUIElement) }
        // Nur so groß wie der Inhalt selbst – nicht der ganze Nachrichten-Block.
        selCG = element.map { AX.textBounds($0, frame: ctx.rect) } ?? ctx.rect
        let sel = cgToCocoa(selCG)
        let frame = sel.union(NSRect(x: click.x - 4, y: click.y - 30, width: 30, height: 34)).insetBy(dx: -24, dy: -24)
        origin = frame.origin
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let local = sel.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let tip = NSPoint(x: click.x - frame.minX, y: click.y - frame.minY)
        let view = MarkerView(frame: NSRect(origin: .zero, size: frame.size))
        view.paint = { bounds in
            OverlayStyle.draw("", rect: local, bounds: bounds, onThisScreen: true)
            if local.insetBy(dx: -30, dy: -30).contains(tip) { SimsalaCursor.draw(tip: tip, time: 10) }
        }
        window.contentView = view
    }

    func show() {
        wanted = true
        window.alphaValue = 0; window.orderFront(nil)
        window.animator().alphaValue = visible ? 1 : 0
        guard scrollMonitor == nil, element != nil else { return }
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel, .leftMouseDragged, .keyDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
    }

    func hide() {
        wanted = false
        window.orderOut(nil)
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil; timer?.invalidate(); timer = nil
    }

    /// Nach jedem Scrollen ~0,6 s lang 30× pro Sekunde nachsehen, wo die Stelle jetzt ist.
    private func follow() {
        followUntil = Date().addingTimeInterval(0.6)
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.update()
                if Date() > self.followUntil { self.timer?.invalidate(); self.timer = nil }
            }
        }
    }

    private func update() {
        guard wanted, let element, let startFrame else { return }
        guard let now = AX.frame(element), now.width > 1 else { setVisible(false); return }   // von der App entfernt
        let dx = now.minX - startFrame.minX, dy = now.minY - startFrame.minY
        let moved = selCG.offsetBy(dx: dx, dy: dy)
        // Größtenteils aus dem Fenster gescrollt → ausblenden.
        if let clip {
            let inside = moved.intersection(clip)
            let share = inside.isNull ? 0 : (inside.width * inside.height) / max(moved.width * moved.height, 1)
            setVisible(share > 0.6)
        }
        window.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y - dy))
    }

    private func setVisible(_ v: Bool) {
        guard v != visible else { return }
        visible = v
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; window.animator().alphaValue = v ? 1 : 0 }
    }

    private final class MarkerView: NSView {
        var paint: (NSRect) -> Void = { _ in }
        override func draw(_ dirtyRect: NSRect) { paint(bounds) }
    }
}

@MainActor
final class ChatPanelController {
    enum Anchor { case top(CGFloat), bottom(CGFloat) }
    private let marker: SelectionMarker

    let panel: ChatPanel
    let session: ChatSession
    var onClosed: (() -> Void)?
    var onMinimized: (() -> Void)?
    /// Wo das Pointer-Symbol in der Menüleiste sitzt (Ziel der Minimier-Animation).
    var statusFrame: () -> NSRect? = { nil }
    private(set) var minimized = false
    /// Fertig geworden, während minimiert → Punkt am Menüleisten-Symbol.
    var unseen = false
    var onFinishedInBackground: (() -> Void)?
    private var busySub: AnyCancellable?
    var title: String { "\(session.ctx.appName) · \(session.ctx.label)" }
    private var anchor: Anchor
    private var x: CGFloat
    private let width: CGFloat = 460
    private var programmaticMove = false
    private var moveObserver: Any?

    init(ctx: CaptureContext) {
        session = ChatSession(ctx: ctx)
        marker = SelectionMarker(ctx: ctx, click: NSEvent.mouseLocation)
        panel = ChatPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 120),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        // Platzierung direkt unter (oder über) der Auswahl
        let sel = cgToCocoa(ctx.rect)
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: sel.midX, y: sel.midY)) } ?? NSScreen.main!
        let vf = screen.visibleFrame
        x = min(max(sel.minX, vf.minX + 8), vf.maxX - width - 8)
        if sel.minY - vf.minY > 340 {
            anchor = .top(sel.minY - 10)
        } else if vf.maxY - sel.maxY > 340 {
            anchor = .bottom(sel.maxY + 10)
        } else {
            anchor = .top(vf.midY + 170)
        }

        let ui = ChatUIState()
        uiState = ui
        busySub = session.$busy.dropFirst().sink { [weak self] busy in
            guard let self, !busy, self.minimized || self.closedForGood else { return }
            self.unseen = true
            self.onFinishedInBackground?()
        }
        let view = ChatView(session: session, ui: ui, dictation: ui.dictation,
                            onClose: { [weak self] in self?.close() },
                            onMinimize: { [weak self] in self?.minimize() },
                            onOpenInClaude: { [weak self] draft in self?.openInClaude(draft: draft) },
                            onHeight: { [weak self] h in self?.resize(to: h) })
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        panel.contentView = host
        panel.onEscape = { [weak self] in self?.close() }

        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.programmaticMove else { return }
                self.anchor = .top(self.panel.frame.maxY)
                self.x = self.panel.frame.minX
            }
        }
    }

    private var outsideMonitor: Any?
    private var uiState: ChatUIState?

    func show() {
        resize(to: 110)
        // weiches Einblenden: leicht von unten, transparent → sichtbar
        let target = panel.frame
        panel.alphaValue = 0
        programmaticMove = true
        panel.setFrame(target.offsetBy(dx: 0, dy: -8), display: false)
        marker.show()
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.programmaticMove = false }
        }
        addOutsideMonitor()
    }

    private func addOutsideMonitor() {
        removeOutsideMonitor()
        // Klick irgendwo daneben (in eine andere App) minimiert das Pop-up in die Menüleiste, wenn darin
        // etwas läuft oder schon geredet wurde – sonst schließt es.
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible, !self.minimized else { return }
                if self.panel.frame.contains(NSEvent.mouseLocation) { return }
                if self.session.busy { self.minimize() } else { self.close() }
            }
        }
    }

    private func resize(to h: CGFloat) {
        let h = ceil(max(h, 60))
        let y: CGFloat
        switch anchor {
        case .top(let t): y = t - h
        case .bottom(let b): y = b
        }
        programmaticMove = true
        panel.setFrame(NSRect(x: x, y: y, width: width, height: h), display: true)
        panel.invalidateShadow()
        programmaticMove = false
    }

    private func openInClaude(draft: String) {
        let ctx = session.ctx, transcript = session.transcript
        uiState?.dictation.stop(send: false)
        removeOutsideMonitor()
        panel.orderOut(nil); marker.hide()
        ClaudeHandoff.open(ctx: ctx, transcript: transcript, draft: draft) { [weak self] problem in
          Task { @MainActor in
            guard let self else { return }
            guard let problem else { self.close(); return }
            self.session.msgs.append(.init(role: "error", text: problem))
            self.marker.show()
            self.panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            self.addOutsideMonitor()
          }
        }
    }

    /// Kachel fliegt in die Menüleiste; Skill/Antwort läuft weiter.
    func minimize() {
        uiState?.dictation.stop(send: false)
        removeOutsideMonitor()
        minimized = true
        marker.hide()
        let from = panel.frame
        let to = statusFrame().map { NSRect(x: $0.midX - 20, y: $0.midY - 10, width: 40, height: 20) }
            ?? NSRect(x: from.midX, y: (panel.screen?.frame.maxY ?? from.maxY) - 10, width: 40, height: 20)
        programmaticMove = true
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.32
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(to, display: true)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.panel.orderOut(nil)
                self.panel.setFrame(from, display: false)
                self.programmaticMove = false
                self.onMinimized?()
            }
        }
    }

    /// Wieder öffnen (aus der Menüleiste) – auch nach dem Schließen.
    func restore() {
        if closedForGood { session.prepareResume(); closedForGood = false }
        minimized = false
        let target = panel.frame
        let from = statusFrame().map { NSRect(x: $0.midX - 20, y: $0.midY - 10, width: 40, height: 20) } ?? target
        programmaticMove = true
        panel.setFrame(from, display: false)
        panel.alphaValue = 0
        marker.show()
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.3
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.programmaticMove = false }
        }
        addOutsideMonitor()
    }

    private(set) var closedForGood = false

    private func removeOutsideMonitor() {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        outsideMonitor = nil
    }

    func close() {
        closedForGood = true
        minimized = false
        uiState?.dictation.stop(send: false)
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        outsideMonitor = nil
        session.stop()
        panel.orderOut(nil); marker.hide()
        onClosed?()
    }
}

// MARK: - Einstellungen

final class SettingsState: ObservableObject {
    @Published var key = Keychain.get() ?? ""
    @Published var model = Settings.model
    @Published var effort = Settings.effort
    @Published var ax = AXIsProcessTrusted()
    @Published var sc = CGPreflightScreenCaptureAccess()
    @Published var saved = false
    @Published var custom = CustomActions.all
    @Published var shortcut = Shortcut.current.display
    @Published var recording = false
    @Published var shortcutError = ""
    var monitor: Any?

    func startRecording() {
        recording = true; shortcutError = ""
        HotKey.unregister()   // damit der alte Shortcut beim Drücken nicht den Pointer startet
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            if e.keyCode == UInt16(kVK_Escape) { self.stopRecording(); return nil }
            if let sc = Shortcut.from(e) {
                Shortcut.current = sc
                self.shortcut = sc.display
                self.stopRecording()
            } else {
                self.shortcutError = T("Bitte mit ⌃, ⌥ oder ⌘ kombinieren (oder eine F-Taste).", "Please combine with ⌃, ⌥ or ⌘ (or use an F key).")
            }
            return nil
        }
    }

    func stopRecording() {
        recording = false
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        NotificationCenter.default.post(name: Shortcut.changed, object: nil)  // Shortcut wieder aktivieren
    }
}

struct SettingsView: View {
    @ObservedObject var st: SettingsState
    @AppStorage("appLanguage") private var appLanguage = "system"
    @AppStorage("checkUpdates") private var checkUpdates = true
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("Claude") {
                Text(ClaudeCLI.path != nil
                     ? T("Ohne API-Key läuft der Chat über dein Claude-Abo (lokales Claude Code). Mit Key über die API.", "Without an API key, chat runs on your Claude subscription (local Claude Code). With a key, via the API.")
                     : T("Claude Code nicht gefunden – bitte einen API-Key eintragen.", "Claude Code not found – please enter an API key."))
                    .font(.caption).foregroundStyle(.secondary)
                SecureField(T("API-Key (optional)", "API key (optional)"), text: $st.key, prompt: Text("sk-ant-…"))
                Picker(T("Modell", "Model"), selection: $st.model) {
                    ForEach(Settings.models, id: \.id) { Text($0.name).tag($0.id) }
                }
                Picker(T("Antworttiefe", "Answer depth"), selection: $st.effort) {
                    Text(T("Schnell", "Fast")).tag("low")
                    Text(T("Ausgewogen", "Balanced")).tag("medium")
                    Text(T("Gründlich", "Thorough")).tag("high")
                }
                Link(T("API-Key in der Claude Console erstellen →", "Create an API key in the Claude Console →"),
                     destination: URL(string: "https://platform.claude.com/settings/keys")!)
                    .font(.caption)
            }
            Section(T("Berechtigungen", "Permissions")) {
                permissionRow(T("Bedienungshilfen (Elemente erkennen, Klick abfangen)", "Accessibility (detect elements, capture clicks)"), ok: st.ax,
                              pane: "Privacy_Accessibility")
                permissionRow(T("Bildschirmaufnahme (Screenshot der Auswahl)", "Screen Recording (screenshot of the selection)"), ok: st.sc,
                              pane: "Privacy_ScreenCapture")
            }
            Section(T("Eigene Schnellaktionen", "Custom quick actions")) {
                Text(T("Simsala schlägt sie vor, wenn sie passen. Steht deine Auswahl in einem eigenen Textfeld, wird das Ergebnis direkt dort eingesetzt.", "Simsala suggests them when they fit. If your selection is in an editable text field, the result is inserted right there."))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(st.custom.indices, id: \.self) { i in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            TextField(T("Name (z. B. Als IG-Story)", "Name (e.g. As IG Story)"), text: Binding(get: { st.custom[i].title }, set: { st.custom[i].title = $0 }))
                                .font(.body.weight(.semibold))
                            TextField(T("Anweisung", "Instruction"), text: Binding(get: { st.custom[i].prompt }, set: { st.custom[i].prompt = $0 }), axis: .vertical)
                                .font(.caption).lineLimit(1...3)
                        }
                        Button(role: .destructive) { st.custom.remove(at: i) } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.red)
                    }
                }
                Button { st.custom.append(CustomAction(title: "", prompt: "")) } label: { Label(T("Aktion hinzufügen", "Add action"), systemImage: "plus") }
            }
            Section("Simsala-Brain") {
                let learned = Brain.summary()
                if learned.isEmpty {
                    Text(T("Simsala merkt sich, welche Schnellfunktion du wo nimmst, und schlägt sie dort zuerst vor. Noch nichts gelernt.", "Simsala remembers which quick action you use where and suggests it there first. Nothing learned yet."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(learned, id: \.self) { Text($0).font(.callout) }
                    Button(T("Alles vergessen", "Forget everything"), role: .destructive) { Brain.forget(); st.objectWillChange.send() }
                }
            }
            Section("Shortcut") {
                HStack {
                    Text(T("Simsala starten", "Start Simsala"))
                    Spacer()
                    Button(action: { st.recording ? st.stopRecording() : st.startRecording() }) {
                        Text(st.recording ? T("Tastenkombination drücken …", "Press key combination …") : st.shortcut)
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .frame(minWidth: 150)
                    }
                    if !st.recording && st.shortcut != Shortcut.standard.display {
                        Button(T("Zurücksetzen", "Reset")) { Shortcut.current = .standard; st.shortcut = Shortcut.standard.display }
                    }
                }
                if !st.shortcutError.isEmpty {
                    Text(st.shortcutError).font(.caption).foregroundStyle(.red)
                } else if st.recording {
                    Text(T("esc bricht ab.", "esc cancels.")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section(T("Sprache", "Language")) {
                Picker(T("Sprache", "Language"), selection: $appLanguage) {
                    Text(T("System", "System")).tag("system")
                    Text("Deutsch").tag("de")
                    Text("English").tag("en")
                }
                HStack {
                    Text(T("Gilt nach Neustart von Simsala.", "Takes effect after restarting Simsala."))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(T("Jetzt neu starten", "Restart now")) { relaunch(resumeOnboarding: false) }
                        .font(.caption)
                }
            }
            Section(T("Updates", "Updates")) {
                Toggle(T("Nach neuen Versionen suchen", "Check for new versions"), isOn: $checkUpdates)
                Text(T("Fragt einmal am Tag bei GitHub nach, ob es eine neue Version gibt. Über dich wird dabei nichts gesendet.",
                       "Asks GitHub once a day whether a new version exists. Nothing about you is sent."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if st.saved { Text(T("Gespeichert ✓", "Saved ✓")).foregroundStyle(.secondary) }
                Spacer()
                Button(T("Sichern", "Save")) {
                    Keychain.set(st.key.trimmingCharacters(in: .whitespacesAndNewlines))
                    Settings.model = st.model
                    Settings.effort = st.effort
                    CustomActions.all = st.custom.filter { !$0.title.isEmpty && !$0.prompt.isEmpty }
                    st.custom = CustomActions.all
                    st.saved = true
                }.keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .onReceive(timer) { _ in st.ax = AXIsProcessTrusted(); st.sc = CGPreflightScreenCaptureAccess() }
    }

    private func permissionRow(_ title: String, ok: Bool, pane: String) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? .green : .red)
            Text(title)
            Spacer()
            if !ok {
                Button(T("Öffnen", "Open")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
                }
            }
        }
    }
}

// MARK: - Einrichtungs-Assistent

final class OnboardingState: ObservableObject {
    @Published var step = 0
    @Published var ax = AXIsProcessTrusted()
    @Published var sc = CGPreflightScreenCaptureAccess()
    @Published var cli = ClaudeCLI.path != nil
    @Published var loggedIn: Bool?          // nil = noch nicht geprüft
    @Published var checking = false
    @Published var claudeApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ClaudeApp.bundle) != nil

    /// Prüft alles neu – inklusive einer echten Mini-Anfrage, ob die Anmeldung klappt.
    @MainActor func checkClaude() {
        cli = ClaudeCLI.path != nil
        claudeApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ClaudeApp.bundle) != nil
        guard cli, !checking else { if !cli { loggedIn = nil }; return }
        checking = true
        Task { @MainActor in
            let out = await QuickComplete.run("Antworte nur mit: OK", timeout: 25) ?? ""
            loggedIn = out.uppercased().contains("OK") && !out.lowercased().contains("login")
            checking = false
        }
    }
    @Published var key = Keychain.get() ?? ""
    @Published var autostart = SMAppService.mainApp.status == .enabled
    @Published var celebrate = false     // kurzer „Berechtigung erteilt“-Moment
    var openedSettings = false           // nur Systemeinstellungen schließen, die wir selbst geöffnet haben
    var waitingSince: Date?              // seit wann wir auf eine Freigabe warten
    @Published var stuck = false         // Schalter vermutlich an, Freigabe kommt trotzdem nicht an
    @Published var repaired = false      // alter Eintrag wurde gelöscht
    var advanceScheduled = false
    let total = 6
}

/// Bildschirmaufnahme: CGPreflight meldet die Freigabe oft erst nach Neustart.
/// Fenstertitel fremder Apps sind aber sofort sichtbar, sobald die Freigabe erteilt ist.
func screenCaptureGranted() -> Bool {
    if CGPreflightScreenCaptureAccess() { return true }
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
    let me = ProcessInfo.processInfo.processIdentifier
    let ignore: Set<String> = ["Window Server", "Dock", "Control Center", "SystemUIServer", "Kontrollzentrum"]
    return list.contains {
        ($0[kCGWindowOwnerPID as String] as? pid_t) != me
        && !ignore.contains($0[kCGWindowOwnerName as String] as? String ?? "")
        && !(($0[kCGWindowName as String] as? String) ?? "").isEmpty
    }
}

/// Ist der macOS-Dialog „Gerätesteuerung und Datenzugriff“ gerade sichtbar?
func accessDialogVisible() -> Bool {
    let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return l.contains { ($0[kCGWindowOwnerName as String] as? String) == "universalAccessAuthWarn" }
}

/// Schließt die Systemeinstellungen und holt den Assistenten wieder nach vorn.
func returnFromSystemSettings() {
    // Kein terminate()/hide() an die Systemeinstellungen: das wäre ein Apple Event und löst den
    // macOS-Dialog „Gerätesteuerung und Datenzugriff“ aus. Stattdessen holen wir uns nach vorn.
    NSApp.activate(ignoringOtherApps: true)
    if let w = NSApp.windows.first(where: { $0.title == T("Simsala einrichten", "Set up Simsala") }) {
        w.level = .floating
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { w.level = .normal }
    }
}

struct OnboardingView: View {
    @ObservedObject var st: OnboardingState
    var onFinish: () -> Void
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let orange = Color(red: 0.85, green: 0.47, blue: 0.34)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<st.total, id: \.self) { i in
                    Capsule().fill(i <= st.step ? orange : Color.secondary.opacity(0.25)).frame(height: 4)
                }
            }.padding(.bottom, 22)

            Group {
                switch st.step {
                case 0: page("cursorarrow.rays", T("Willkommen bei Simsala", "Welcome to Simsala"),
                             T("Zeig auf irgendwas auf deinem Bildschirm – einen Slack-Thread, eine Tabelle, einen Kalendertag – und frag Claude direkt dazu. Ohne App-Wechsel.\n\nDie Einrichtung dauert etwa eine Minute.", "Point at anything on your screen – a Slack thread, a spreadsheet, a calendar day – and ask Claude about it right there. No app switching.\n\nSetup takes about a minute.")) { EmptyView() }
                case 1: page("sparkles", T("Verbindung zu Claude", "Connect to Claude"),
                             T("Simsala nutzt dein Claude-Abo über Claude Code. Einmal einrichten, dann läuft alles von selbst.", "Simsala uses your Claude subscription via Claude Code. Set it up once and everything just works.")) {
                        VStack(alignment: .leading, spacing: 10) {
                            status(st.cli, st.cli ? T("Claude Code installiert", "Claude Code installed") : T("Claude Code fehlt", "Claude Code missing"))
                            if !st.cli {
                                Text(T("Klick auf „Installieren“: Der Befehl wird kopiert und das Terminal geht auf. Dort ⌘V und ↩︎, kurz warten, dann „Nochmal prüfen“.", "Click “Install”: the command is copied and Terminal opens. Press ⌘V and ↩︎ there, wait a moment, then click “Check again”."))
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                Button(T("Installieren", "Install")) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString("curl -fsSL https://claude.ai/install.sh | bash", forType: .string)
                                    if let t = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
                                        NSWorkspace.shared.open(t)
                                    }
                                }
                            } else {
                                status(st.loggedIn == true, st.checking ? T("Prüfe Anmeldung …", "Checking sign-in …")
                                       : st.loggedIn == true ? T("Angemeldet – Antworten funktionieren", "Signed in – answers work")
                                       : st.loggedIn == false ? T("Nicht angemeldet", "Not signed in") : T("Anmeldung noch nicht geprüft", "Sign-in not checked yet"))
                                if st.loggedIn == false {
                                    Text(T("Im Terminal „claude“ eingeben, ↩︎ drücken und mit deinem Claude-Konto anmelden. Danach „Nochmal prüfen“.", "In Terminal, type “claude”, press ↩︎ and sign in with your Claude account. Then click “Check again”."))
                                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                    Button(T("Terminal öffnen", "Open Terminal")) {
                                        if let t = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
                                            NSWorkspace.shared.open(t)
                                        }
                                    }
                                }
                            }
                            status(st.claudeApp, st.claudeApp ? T("Claude-App installiert", "Claude app installed") : T("Claude-App fehlt (für „In Claude öffnen“ und Skills)", "Claude app missing (needed for “Open in Claude” and skills)"))
                            if !st.claudeApp {
                                Link(T("Claude-App laden →", "Get the Claude app →"), destination: URL(string: "https://claude.ai/download")!)
                            }
                            Button(st.checking ? T("Prüfe …", "Checking …") : T("Nochmal prüfen", "Check again")) { st.checkClaude() }
                                .disabled(st.checking)
                        }
                        .onAppear { st.checkClaude() }
                    }
                case 2: page("hand.point.up.left", T("Bedienungshilfen erlauben", "Allow Accessibility"),
                             T("Damit Simsala erkennt, worauf du zeigst, und deinen Klick abfangen kann.\n\n1. Auf „Freigabe anfragen“ klicken.\n2. Im macOS-Fenster „Systemeinstellungen öffnen“ wählen.\n3. „Simsala“ einschalten. Der Haken hier wird automatisch grün.", "So Simsala can tell what you’re pointing at and capture your click.\n\n1. Click “Request access”.\n2. In the macOS dialog, choose “Open System Settings”.\n3. Turn on “Simsala”. The checkmark here turns green automatically.")) {
                        VStack(alignment: .leading, spacing: 10) {
                            granted(st.ax)
                            if !st.ax { Button(T("Freigabe anfragen", "Request access")) {
                                // Der macOS-Dialog trägt die App in die Liste ein und hat selbst einen
                                // „Systemeinstellungen öffnen“-Button – den nutzen wir, statt die Einstellungen
                                // parallel zu öffnen (sonst bleibt der Dialog verwaist stehen).
                                let o = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                                _ = AXIsProcessTrustedWithOptions(o)
                                st.openedSettings = true
                                if st.waitingSince == nil { st.waitingSince = Date() }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                    if !accessDialogVisible() { openPane("Privacy_Accessibility") }
                                }
                            } }
                            if !st.ax { repairHint("Accessibility") }
                        }
                    }
                case 3: page("camera.viewfinder", T("Bildschirmaufnahme erlauben", "Allow Screen Recording"),
                             T("Damit Claude sieht, worauf du zeigst. Es wird nur die Stelle fotografiert, die du auswählst – und nur, wenn du den Shortcut drückst.\n\nSobald du die Freigabe erteilst, startet Simsala kurz neu und macht hier weiter.", "So Claude can see what you’re pointing at. Only the spot you select is captured – and only when you press the shortcut.\n\nOnce you grant access, Simsala restarts briefly and continues here.")) {
                        VStack(alignment: .leading, spacing: 10) {
                            granted(st.sc)
                            HStack {
                                if !st.sc { Button(T("Systemeinstellungen öffnen", "Open System Settings")) {
                                    st.openedSettings = true
                                    if st.waitingSince == nil { st.waitingSince = Date() }
                                    CGRequestScreenCaptureAccess(); openPane("Privacy_ScreenCapture")
                                } }
                            }
                            if !st.sc { repairHint("ScreenCapture") }
                        }
                    }
                case 4: page("power", T("Automatisch starten", "Launch automatically"),
                             T("Soll Simsala beim Anmelden automatisch starten? Dann ist der Shortcut immer bereit.", "Launch Simsala automatically at login? Then the shortcut is always ready.")) {
                        Toggle(T("Beim Anmelden starten", "Launch at login"), isOn: Binding(get: { st.autostart }, set: { on in
                            do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
                            st.autostart = SMAppService.mainApp.status == .enabled
                        })).toggleStyle(.switch)
                    }
                default: page("checkmark.seal.fill", T("Fertig!", "All set!"),
                              T("So geht's:", "Here’s how:")) {
                        VStack(alignment: .leading, spacing: 8) {
                            row(Shortcut.current.display, T("Simsala starten", "Start Simsala"))
                            row(T("Klicken", "Click"), T("Element auswählen → Chat öffnet sich", "Select element → chat opens"))
                            row(T("Ziehen", "Drag"), T("Bereich auswählen", "Select area"))
                            row(T("Scrollen", "Scroll"), T("Auswahl größer / kleiner", "Grow / shrink selection"))
                            row("esc", T("Abbrechen / Chat schließen", "Cancel / close chat"))
                            Text(T("Simsala lebt in der Menüleiste (Symbol mit dem Mauszeiger).", "Simsala lives in the menu bar (the pointer icon)."))
                                .font(.caption).foregroundStyle(.secondary).padding(.top, 6)
                        }
                    }
                }
            }
            Spacer(minLength: 16)
            HStack {
                if st.step > 0 { Button(T("Zurück", "Back")) { st.step -= 1 } }
                Spacer()
                Button(st.step == st.total - 1 ? T("Los geht's", "Get started") : T("Weiter", "Continue")) {
                    if st.step == 1, !st.key.isEmpty { Keychain.set(st.key.trimmingCharacters(in: .whitespacesAndNewlines)) }
                    if st.step == st.total - 1 { onFinish() } else { st.step += 1 }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(st.step == 1 && !st.cli && st.key.isEmpty)
            }
        }
        .padding(28)
        .frame(width: 520, height: 440)
        .onReceive(timer) { _ in tick() }
        .onAppear { if (st.step == 2 && st.ax) || (st.step == 3 && st.sc) { grantedNow(relaunchAfter: false) } }
        .onChange(of: st.step) { _ in UserDefaults.standard.set(st.step, forKey: "onboardingStep") }
    }

    private func page<V: View>(_ icon: String, _ title: String, _ text: String, @ViewBuilder extra: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(orange)
            Text(title).font(.title2.bold())
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            extra()
        }
    }
    private func status(_ ok: Bool, _ text: String) -> some View {
        Label(text, systemImage: ok ? "checkmark.circle.fill" : "circle.dashed")
            .foregroundStyle(ok ? .green : .secondary).font(.headline)
    }
    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(.system(.body, design: .rounded).bold()).frame(width: 130, alignment: .leading)
            Text(v).foregroundStyle(.secondary)
        }
    }
    private func tick() {
        st.cli = ClaudeCLI.path != nil
        let ax = AXIsProcessTrusted()
        if ax && !st.ax { st.ax = true; if st.step == 2 { grantedNow(relaunchAfter: false) } } else { st.ax = ax }
        if !st.sc, st.step == 3, screenCaptureGranted() {
            st.sc = true
            grantedNow(relaunchAfter: !CGPreflightScreenCaptureAccess())
        } else if !st.sc { st.sc = CGPreflightScreenCaptureAccess() }
        let waiting = (st.step == 2 && !st.ax) || (st.step == 3 && !st.sc)
        if !waiting { st.waitingSince = nil; st.stuck = false; st.repaired = false }
        else if !st.stuck, let t = st.waitingSince, Date().timeIntervalSince(t) > 15 { withAnimation { st.stuck = true } }
    }

    /// Wird der Haken nicht grün, obwohl der Schalter an ist, hängt meist ein alter Eintrag einer früheren
    /// Simsala-Version (andere Signatur). Ein Klick löscht ihn und fragt neu an.
    @ViewBuilder private func repairHint(_ service: String) -> some View {
        if st.repaired {
            Text(T("Alter Eintrag gelöscht. Schalte „Simsala“ in der Liste jetzt noch einmal ein.",
                   "Old entry removed. Now turn on “Simsala” in the list once more."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if st.stuck {
            VStack(alignment: .leading, spacing: 6) {
                Text(T("Schalter ist an, aber hier wird nichts grün? Dann hängt in macOS noch ein alter Eintrag von einer früheren Simsala-Version.",
                       "The switch is on but nothing turns green here? Then macOS still holds an old entry from an earlier Simsala version."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button(T("Reparieren", "Repair")) { repair(service) }
            }
        }
    }

    private func repair(_ service: String) {
        PermissionRepair.reset([service])
        st.repaired = true; st.stuck = false; st.waitingSince = Date(); st.openedSettings = true
        if service == "Accessibility" {
            let o = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(o)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                if !accessDialogVisible() { openPane("Privacy_Accessibility") }
            }
        } else {
            CGRequestScreenCaptureAccess(); openPane("Privacy_ScreenCapture")
        }
    }

    /// Freigabe erkannt: Systemeinstellungen zu, Assistent nach vorn, grüner Haken, dann automatisch weiter.
    private func grantedNow(relaunchAfter: Bool) {
        guard !st.advanceScheduled else { return }
        st.advanceScheduled = true
        if st.openedSettings || relaunchAfter { returnFromSystemSettings() }
        st.openedSettings = false
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { st.celebrate = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if relaunchAfter {
                // macOS aktiviert die Bildschirmaufnahme erst nach Neustart – danach geht's bei Schritt 5 weiter.
                UserDefaults.standard.set(4, forKey: "onboardingStep")
                relaunch()
                return
            }
            withAnimation { st.celebrate = false; st.step += 1 }
            st.advanceScheduled = false
        }
    }

    @ViewBuilder private func granted(_ ok: Bool) -> some View {
        if ok {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 26))
                    .scaleEffect(st.celebrate ? 1.15 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Berechtigung erteilt", "Permission granted")).font(.headline)
                    if st.celebrate { Text(st.step == 3 && !CGPreflightScreenCaptureAccess()
                                           ? T("Simsala startet kurz neu …", "Simsala is restarting …") : T("Weiter geht's …", "Moving on …"))
                        .font(.caption).foregroundStyle(.secondary) }
                }
            }
            .foregroundStyle(.green)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.green.opacity(0.12)))
            .transition(.scale.combined(with: .opacity))
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(T("Warte auf Freigabe …", "Waiting for access …")).foregroundStyle(.secondary)
            }
        }
    }

    private func openPane(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

func relaunch(resumeOnboarding: Bool = true) {
    if resumeOnboarding {
        UserDefaults.standard.set(true, forKey: "resumeOnboarding")
        if UserDefaults.standard.object(forKey: "onboardingStep") == nil { UserDefaults.standard.set(3, forKey: "onboardingStep") }
    }
    let path = Bundle.main.bundlePath
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "sleep 1; /usr/bin/open \"\(path)\""]
    try? p.run()
    NSApp.terminate(nil)
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let pointer = PointerController()
    private var triggerItem: NSMenuItem?

    private func applyShortcut() {
        let sc = Shortcut.current
        let ok = HotKey.register(keyCode: sc.keyCode, modifiers: sc.modifiers) { [weak self] in self?.trigger() }
        triggerItem?.title = T("Simsala starten", "Start Simsala") + "  (\(sc.display))" + (ok ? "" : T(" – belegt!", " – in use!"))
    }
    private var chat: ChatPanelController?
    private var recents: [ChatPanelController] = []   // neueste zuerst
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ImageSense.prewarm()
        PermissionRepair.cleanUpAfterSignatureChange()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = WandIcon.menuBar

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        rebuildMenu(menu)

        applyShortcut()
        NotificationCenter.default.addObserver(forName: Shortcut.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyShortcut() }
        }
        pointer.onSelect = { [weak self] sel in self?.handle(sel) }
        Updates.start { [weak self] in self?.updateUnseen = true; self?.updateBadge() }

        let d = UserDefaults.standard
        if !d.bool(forKey: "onboarded") || d.bool(forKey: "resumeOnboarding") || !AXIsProcessTrusted() {
            showOnboarding(step: d.bool(forKey: "onboarded") && !d.bool(forKey: "resumeOnboarding")
                           ? 2 : d.integer(forKey: "onboardingStep"))
            d.set(false, forKey: "resumeOnboarding")
        } else {
            MenuBarCheck.check(statusItem)
        }
    }

    @objc func openOnboarding() { showOnboarding(step: 0) }

    // MARK: Menü mit den letzten Chats

    private var updateUnseen = false

    @objc private func openUpdate() {
        if let u = Updates.available?.url { NSWorkspace.shared.open(u) }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
        updateUnseen = false
        recents.forEach { $0.unseen = false }
        updateBadge()
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        if let u = Updates.available {
            let item = menu.addItem(withTitle: T("Update verfügbar: Simsala \(u.version) …", "Update available: Simsala \(u.version) …"),
                                    action: #selector(openUpdate), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
            menu.addItem(.separator())
        }
        triggerItem = menu.addItem(withTitle: "", action: #selector(trigger), keyEquivalent: "")
        triggerItem?.target = self
        applyShortcutTitle()
        let list = recents.filter { !$0.session.msgs.isEmpty || $0.minimized }
        if !list.isEmpty {
            menu.addItem(.separator())
            let h = menu.addItem(withTitle: T("Letzte Chats", "Recent chats"), action: nil, keyEquivalent: ""); h.isEnabled = false
            for c in list.prefix(3) { menu.addItem(chatItem(c)) }
            if list.count > 3 {
                let more = NSMenuItem(title: T("Mehr …", "More …"), action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for c in list.dropFirst(3) { sub.addItem(chatItem(c)) }
                more.submenu = sub
                menu.addItem(more)
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: T("Einstellungen …", "Settings …"), action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: T("Einrichtung …", "Setup …"), action: #selector(openOnboarding), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: T("Simsala beenden", "Quit Simsala"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func chatItem(_ c: ChatPanelController) -> NSMenuItem {
        let t = c.title.count > 48 ? String(c.title.prefix(47)) + "…" : c.title
        let state = c.session.busy ? "  ⏳" : (c.unseen ? "  ●" : "")
        let item = NSMenuItem(title: t + state, action: #selector(reopenChat(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = c
        item.image = c.session.ctx.sourceIcon.map { i in let x = i.copy() as! NSImage; x.size = NSSize(width: 16, height: 16); return x }
        let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: L10n.isGerman ? "de_DE" : "en_US"); f.unitsStyle = .short
        item.toolTip = f.localizedString(for: c.session.created, relativeTo: Date())
        return item
    }

    @objc private func reopenChat(_ sender: NSMenuItem) {
        guard let c = sender.representedObject as? ChatPanelController else { return }
        if let cur = chat, cur !== c, cur.panel.isVisible { cur.minimize() }
        chat = c
        recents.removeAll { $0 === c }; recents.insert(c, at: 0)
        c.unseen = false
        c.restore()
        updateBadge()
    }

    /// Orangener Punkt am Symbol, wenn ein minimierter Chat fertig ist.
    private func updateBadge() {
        let any = recents.contains { $0.unseen } || updateUnseen
        statusItem.button?.contentTintColor = any ? claudeOrange : nil
        statusItem.button?.image = WandIcon.menuBar
        statusItem.button?.title = any ? "●" : ""
        statusItem.button?.imagePosition = .imageLeading
        statusItem.length = any ? NSStatusItem.variableLength : NSStatusItem.squareLength
    }

    private func applyShortcutTitle() {
        triggerItem?.title = T("Simsala starten", "Start Simsala") + "  (\(Shortcut.current.display))"
    }

    func showOnboarding(step: Int) {
        let st = OnboardingState(); st.step = step
        let w = onboardingWindow ?? NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 440),
                                              styleMask: [.titled, .closable, .fullSizeContentView],
                                              backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.title = T("Simsala einrichten", "Set up Simsala")
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: OnboardingView(st: st) { [weak self] in
            UserDefaults.standard.set(true, forKey: "onboarded")
            UserDefaults.standard.removeObject(forKey: "onboardingStep")
            self?.onboardingWindow?.close()
            if let item = self?.statusItem { MenuBarCheck.check(item, after: 1) }
        })
        w.center()
        onboardingWindow = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    @objc func trigger() {
        if pointer.active {
            if pointer.startedRecently { pointer.selectPage() } else { pointer.cancel() }
            return
        }
        if let c = chat, c.panel.isVisible { c.session.busy ? c.minimize() : c.close() }
        chat = nil
        guard AXIsProcessTrusted() else { showOnboarding(step: 2); return }
        QuickComplete.prewarm()
        pointer.start()
    }

    private func handle(_ sel: Selection) {
        Task { @MainActor in
            var ctx = await CaptureContext.build(sel)
            // Läuft die Vorauswahl für genau dieses Element noch, kurz darauf warten (max. 1 s).
            var waited = 0
            while Prefetch.isRunning(bundle: ctx.bundleID, rect: ctx.rect), waited < 10 {
                try? await Task.sleep(nanoseconds: 100_000_000); waited += 1
            }
            ctx.sense = Prefetch.sense(bundle: ctx.bundleID, rect: ctx.rect)
            if ctx.sense == nil, ctx.wantsSense, let img = ctx.selectionImage { ctx.sense = await ImageSense.analyze(img) }
            let c = ChatPanelController(ctx: ctx)
            c.statusFrame = { [weak self] in self?.statusItem.button?.window?.frame }
            c.onClosed = { [weak self, weak c] in
                guard let self, let c else { return }
                if self.chat === c { self.chat = nil }
                if c.session.msgs.isEmpty { self.recents.removeAll { $0 === c } }
            }
            c.onMinimized = { [weak self, weak c] in if let self, self.chat === c { self.chat = nil } }
            c.onFinishedInBackground = { [weak self] in self?.updateBadge() }
            if let cur = chat, cur.panel.isVisible { cur.session.busy ? cur.minimize() : cur.close() }
            chat = c
            recents.insert(c, at: 0)
            if recents.count > 10 { recents.removeLast() }
            c.show()
        }
    }

    @objc func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 620),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Simsala"
            w.contentView = NSHostingView(rootView: SettingsView(st: SettingsState()))
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

@main @MainActor
enum Main {
    static let delegate = AppDelegate()
    static func main() {
        // Routing-Selbsttest ohne Oberfläche: Simsala --route-test fälle.jsonl  → je Zeile JSON mit Situation + 3 Vorschlägen
        if let i = CommandLine.arguments.firstIndex(of: "--route-test"), i + 1 < CommandLine.arguments.count {
            RouteTest.run(CommandLine.arguments[i + 1]); exit(0)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}


/// Zauberstab fürs Menüleisten-Symbol (Template: macOS färbt es weiß bzw. schwarz).
enum WandIcon {
    static let menuBar: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            // Stiel
            let stick = NSBezierPath()
            stick.move(to: NSPoint(x: 9.2, y: 9.2)); stick.line(to: NSPoint(x: 16, y: 16))
            stick.lineWidth = 2; stick.lineCapStyle = .round; stick.stroke()
            // Ring am Stiel
            let ring = NSBezierPath()
            ring.move(to: NSPoint(x: 9.6, y: 12.4)); ring.line(to: NSPoint(x: 12.4, y: 9.6))
            ring.lineWidth = 1.6; ring.lineCapStyle = .round; ring.stroke()
            // Stern, weich abgerundet
            let star = NSBezierPath()
            let c = NSPoint(x: 7.0, y: 7.1), ro: CGFloat = 5.0, ri: CGFloat = 2.35, rot = -CGFloat.pi / 2 - 0.26
            for i in 0..<10 {
                let r = i % 2 == 0 ? ro : ri, a = rot + CGFloat(i) * .pi / 5
                let pt = NSPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                i == 0 ? star.move(to: pt) : star.line(to: pt)
            }
            star.close(); star.lineJoinStyle = .round; star.lineWidth = 1.3
            star.fill(); star.stroke()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Simsala"
        return img
    }()
}


/// Gestapelte Miniaturen der Mehrfachauswahl im Pop-up (ploppen nacheinander auf).
final class ShownFlag: ObservableObject { @Published var on = false }

struct ThumbStack: View {
    let images: [CGImage]
    @StateObject private var flag = ShownFlag()
    private var shown: Bool { flag.on }
    var body: some View {
        HStack(spacing: -8) {
            ForEach(Array(images.prefix(5).enumerated()), id: \.offset) { i, img in
                Image(decorative: img, scale: 2).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white, lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
                    .zIndex(Double(-i))
                    .scaleEffect(shown ? 1 : 0.3).opacity(shown ? 1 : 0)
                    .animation(.spring(response: 0.35, dampingFraction: 0.55).delay(Double(i) * 0.07), value: shown)
            }
        }
        .onAppear { DispatchQueue.main.async { flag.on = true } }
    }
}


// MARK: - Update-Hinweis

/// Fragt einmal am Tag bei GitHub nach der neuesten Version. Sendet nichts über den Nutzer –
/// nur eine normale Anfrage an die öffentliche GitHub-API. Abschaltbar in den Einstellungen.
@MainActor
enum Updates {
    static let repo = "ItsSickRanchez/simsala"
    private(set) static var available: (version: String, url: URL)?
    static var enabled: Bool { UserDefaults.standard.object(forKey: "checkUpdates") as? Bool ?? true }

    static func start(onFound: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            while true {
                if enabled { await check(onFound) }
                try? await Task.sleep(nanoseconds: 24 * 3600 * 1_000_000_000)
            }
        }
    }

    static func check(_ onFound: @MainActor () -> Void) async {
        guard let u = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return }
        var req = URLRequest(url: u)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = j["tag_name"] as? String else { return }
        let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let mine = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        guard isNewer(latest, than: mine) else { available = nil; return }
        let page = (j["html_url"] as? String).flatMap(URL.init(string:))
            ?? URL(string: "https://github.com/\(repo)/releases/latest")!
        let isNew = available?.version != latest
        available = (latest, page)
        if isNew { onFound() }
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
}
