// Simsala – Setup-Hilfen: hängende Freigaben reparieren und ein verstecktes Menüleisten-Symbol finden.
//
// Freigaben: macOS merkt sich Bedienungshilfen und Bildschirmaufnahme pro App anhand ihrer Signatur.
// Ändert sich die Signatur (neuer Ad-hoc-Build, anderes Zertifikat), bleibt der alte Eintrag in der Liste
// stehen – der Schalter steht auf „an“, gilt aber nicht für die laufende App, und der Haken wird nie grün.
// Abhilfe: den Eintrag der App mit `tccutil reset … <Bundle-ID>` löschen und neu anfragen.
//
// Symbol: Menüleisten-Verwalter (iBar, Bartender, Ice …) verstecken neue Symbole, und auf Macs mit
// Kamera-Aussparung verschwinden Symbole hinter der Aussparung, wenn die Leiste voll ist.

import AppKit
import ApplicationServices
import Security

// MARK: - Freigaben

enum PermissionRepair {
    /// Designated Requirement der laufenden App. Bei echtem Zertifikat über Updates gleich,
    /// bei Ad-hoc-Signatur bei jedem Build anders (dann taugen alte Freigaben ohnehin nichts).
    static func signatureRequirement() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var req: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(staticCode, [], &req) == errSecSuccess, let req else { return nil }
        var s: CFString?
        guard SecRequirementCopyString(req, [], &s) == errSecSuccess, let s else { return nil }
        return s as String
    }

    /// Löscht die Einträge dieser App (nur dieser) aus den Datenschutz-Listen. Braucht kein Admin-Passwort.
    @discardableResult
    static func reset(_ services: [String]) -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        var ok = true
        for s in services {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            p.arguments = ["reset", s, id]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do { try p.run(); p.waitUntilExit(); ok = ok && p.terminationStatus == 0 } catch { ok = false }
        }
        return ok
    }

    /// Beim Start: Hat sich die Signatur seit dem letzten Start geändert und fehlt eine Freigabe,
    /// sind die alten Einträge wertlos und würden nur verwirren – vor der Einrichtung entfernen.
    static func cleanUpAfterSignatureChange() {
        let d = UserDefaults.standard
        guard let now = signatureRequirement() else { return }
        let last = d.string(forKey: "signatureRequirement")
        d.set(now, forKey: "signatureRequirement")
        guard let last, last != now else { return }
        var stale: [String] = []
        if !AXIsProcessTrusted() { stale.append("Accessibility") }
        if !CGPreflightScreenCaptureAccess() { stale.append("ScreenCapture") }
        if !stale.isEmpty { reset(stale) }
    }
}

// MARK: - Menüleisten-Symbol

@MainActor
enum MenuBarCheck {
    /// Bekannte Menüleisten-Verwalter: Bundle-ID → Name.
    static let managers: [(id: String, name: String)] = [
        ("cn.better365.iBar", "iBar"),
        ("com.surteesstudios.Bartender", "Bartender"),
        ("com.jordanbaird.Ice", "Ice"),
        ("com.dwarvesv.minimalbar", "Hidden Bar"),
        ("com.mortennn.Dozer", "Dozer"),
    ]
    static let iBar = "cn.better365.iBar"

    static func runningManager() -> (id: String, name: String)? {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return managers.first { running.contains($0.id) }
    }

    /// Sieht man das Symbol wirklich? Nein, wenn es außerhalb des Bildschirms liegt (Verwalter schieben
    /// versteckte Symbole weg) oder hinter der Kamera-Aussparung steckt.
    static func isVisible(_ item: NSStatusItem) -> Bool {
        guard item.isVisible, let w = item.button?.window, let screen = w.screen else { return false }
        let f = w.frame
        guard f.width > 0, f.minX >= screen.frame.minX, f.maxX <= screen.frame.maxX else { return false }
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea,
           f.maxX > l.maxX, f.minX < r.minX { return false }
        return true
    }

    /// Prüft kurz nach dem Start, ob das Symbol zu sehen ist, und hilft einmal pro Problem.
    static func check(_ item: NSStatusItem, after delay: Double = 4) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let d = UserDefaults.standard
            if isVisible(item) { d.removeObject(forKey: "menuBarHintShown"); return }
            guard !d.bool(forKey: "menuBarHintShown") else { return }
            d.set(true, forKey: "menuBarHintShown")
            showHint()
        }
    }

    static func showHint() {
        let a = NSAlert()
        a.icon = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: nil)
        a.messageText = T("Das Simsala-Symbol ist versteckt", "The Simsala icon is hidden")
        let shortcut = T("Starten kannst du Simsala jederzeit mit \(Shortcut.current.display).",
                         "You can always start Simsala with \(Shortcut.current.display).")
        if let m = runningManager() {
            a.informativeText = T("\(m.name) blendet neue Symbole in der Menüleiste aus – auch das von Simsala.",
                                  "\(m.name) hides new menu bar icons – including Simsala’s.")
                + (m.id == iBar
                   ? T(" Simsala kann sich in iBar selbst auf „immer anzeigen“ stellen (iBar und Simsala starten dafür kurz neu).",
                       " Simsala can set itself to “always show” in iBar (iBar and Simsala restart briefly).")
                   : T(" Öffne \(m.name) und stell Simsala dort auf „immer anzeigen“.",
                       " Open \(m.name) and set Simsala to “always show”."))
                + "\n\n" + shortcut
            if m.id == iBar {
                a.addButton(withTitle: T("In iBar immer anzeigen", "Always show in iBar"))
                a.addButton(withTitle: T("Später", "Later"))
                NSApp.activate(ignoringOtherApps: true)
                if a.runModal() == .alertFirstButtonReturn { pinInIBar() }
                return
            }
        } else {
            a.informativeText = T("Deine Menüleiste ist zu voll: Das Symbol steckt hinter der Kamera-Aussparung. Halte ⌘ gedrückt und zieh Symbole, die du nicht brauchst, aus der Leiste – dann rückt Simsala nach.",
                                  "Your menu bar is too full: the icon sits behind the camera notch. Hold ⌘ and drag icons you don’t need out of the bar – Simsala will move into view.")
                + "\n\n" + shortcut
        }
        a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    /// Trägt Simsala in iBar als „immer anzeigen“ ein. iBar muss dafür beendet sein (sonst überschreibt es
    /// die Einstellung beim Beenden), und Simsala muss nach iBar starten, damit iBar das Symbol neu einordnet.
    static func pinInIBar() {
        guard let id = Bundle.main.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: iBar) else { return }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: iBar) { app.terminate() }
        DispatchQueue.global().async {
            for _ in 0..<50 where !NSRunningApplication.runningApplications(withBundleIdentifier: iBar).isEmpty {
                Thread.sleep(forTimeInterval: 0.1)
            }
            NSRunningApplication.runningApplications(withBundleIdentifier: iBar).forEach { $0.forceTerminate() }
            let dom = iBar as CFString
            let entry = "Item-0 >>> \(id)"
            var always = CFPreferencesCopyAppValue("arrOfAlwaysDisplay" as CFString, dom) as? [String] ?? []
            var hidden = CFPreferencesCopyAppValue("arrOfNormalHidden" as CFString, dom) as? [String] ?? []
            var pos = CFPreferencesCopyAppValue("dicOfAlwaysDisplay" as CFString, dom) as? [String: Int] ?? [:]
            if !always.contains(entry) { always.append(entry) }
            hidden.removeAll { $0 == entry }
            if pos[entry] == nil { pos[entry] = 300 }
            CFPreferencesSetAppValue("arrOfAlwaysDisplay" as CFString, always as CFArray, dom)
            CFPreferencesSetAppValue("arrOfNormalHidden" as CFString, hidden as CFArray, dom)
            CFPreferencesSetAppValue("dicOfAlwaysDisplay" as CFString, pos as CFDictionary, dom)
            CFPreferencesAppSynchronize(dom)
            DispatchQueue.main.async {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
                    // Erst wenn iBar steht, Simsala neu starten: dann legt Simsala sein Symbol neu an und iBar zeigt es.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        UserDefaults.standard.removeObject(forKey: "menuBarHintShown")
                        relaunch(resumeOnboarding: false)
                    }
                }
            }
        }
    }
}
