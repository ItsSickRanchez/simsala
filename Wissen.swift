// Simsala – Wissen der Ausgabe (Firma, Team, Formate, Personen).
// Liegt als Dateien vor, damit es sich ohne neuen Build aktualisieren lässt:
//   ~/Library/Application Support/Simsala/wissen/kontext.md  – kurzer Überblick, geht bei jeder Frage mit
//   ~/Library/Application Support/Simsala/wissen/kartei.tsv  – eine Zeile je Person/Firma: Name<TAB>Beschreibung
// Fehlt der Ordner, nimmt Simsala das mitgelieferte Wissen aus der App (Resources/wissen). Die öffentliche Ausgabe hat keins.

import Foundation

enum Wissen {
    private struct Stand { var kontext = ""; var kartei: [(name: String, zeile: String)] = []; var datum: Date? }
    private static var stand = Stand()

    private static var ordner: URL? {
        let fm = FileManager.default
        let eigen = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Simsala/wissen")
        if fm.fileExists(atPath: eigen.appendingPathComponent("kontext.md").path) { return eigen }
        if let r = Bundle.main.resourceURL?.appendingPathComponent("wissen"), fm.fileExists(atPath: r.path) { return r }
        return nil
    }

    /// Lädt neu, wenn sich die Dateien geändert haben (der Nachtlauf schreibt sie).
    private static func laden() {
        guard let o = ordner else { stand = Stand(); return }
        let k = o.appendingPathComponent("kontext.md"), t = o.appendingPathComponent("kartei.tsv")
        let d = [k, t].compactMap { (try? FileManager.default.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date }.max()
        if d != nil, d == stand.datum { return }
        var s = Stand(datum: d)
        s.kontext = String((try? String(contentsOf: k, encoding: .utf8))?.prefix(6000) ?? "")
        let zeilen = ((try? String(contentsOf: t, encoding: .utf8)) ?? "").split(separator: "\n")
        s.kartei = zeilen.compactMap { z in
            let teile = z.split(separator: "\t", maxSplits: 1)
            guard teile.count == 2, teile[0].count >= 3 else { return nil }
            return (" " + teile[0].lowercased() + " ", String(teile[1]))
        }
        stand = s
    }

    /// Kontext für Claude: Überblick plus die Personen/Firmen, die in der Auswahl vorkommen.
    static func block(for text: String) -> String {
        laden()
        guard !stand.kontext.isEmpty || !stand.kartei.isEmpty else { return "" }
        let t = " " + text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ") + " "
        let treffer = stand.kartei.filter { t.contains(norm($0.name)) }.prefix(8).map(\.zeile)
        var out = stand.kontext
        if !treffer.isEmpty { out += "\n\nIn der Auswahl erkannt:\n" + treffer.joined(separator: "\n") }
        return out
    }

    private static func norm(_ s: String) -> String {
        " " + s.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ") + " "
    }
}
