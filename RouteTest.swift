// Simsala – Routing-Selbsttest (ohne Oberfläche, ohne Claude-Aufruf).
// Eingabe: JSONL, je Zeile ein Fall: {"id":"…","app":"slack","host":"…","url":"…","role":"AXStaticText","text":"…",
//   "ocr":"…","link":"…","title":"…","labels":["screenshot"]}
// Ausgabe: je Fall {"id","situation","news","chips":[ids]} – so lassen sich Tausende Fälle automatisch prüfen.

import Foundation

enum RouteTest {
    static func run(_ path: String) {
        guard let data = FileManager.default.contents(atPath: path), let text = String(data: data, encoding: .utf8) else {
            FileHandle.standardError.write("Datei nicht lesbar: \(path)\n".data(using: .utf8)!); return
        }
        for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
            let str = { (k: String) in (o[k] as? String) ?? "" }
            let t = str("text"), title = str("title")
            var s = ContextSignals(app: str("app").lowercased(), bundle: str("bundle").lowercased(), host: str("host").lowercased(),
                                   url: str("url").lowercased(), role: str("role").isEmpty ? "AXStaticText" : str("role"), text: t,
                                   lower: " " + (t + " " + str("label") + " " + title + " " + str("ocr")).lowercased() + " ", isRegion: (o["region"] as? Bool) ?? false)
            s.labels = (o["labels"] as? [String]) ?? []
            s.ocr = str("ocr"); s.link = str("link"); s.title = title; s.label = str("label")
            let sit = Situations.detect(s)
            let chips = Catalog.rank(s)
            let out: [String: Any] = ["id": o["id"] ?? "", "situation": sit?.id ?? "", "news": s.newsKind ?? "",
                                      "chips": chips.map(\.id), "titles": chips.map(\.title)]
            if let d = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]), let l = String(data: d, encoding: .utf8) { print(l) }
        }
    }
}
