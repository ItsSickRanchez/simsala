// Simsala – lokale Bilderkennung (Apple Vision, läuft komplett auf dem Mac, nichts verlässt das Gerät)
//
// Liefert für ein Bild der Auswahl: Szenen-Labels (beach, food, document …) und erkannten Text.
// Damit weiß Simsala auch bei Bildern ohne Text, ob es ein Urlaubsfoto, ein Gericht, ein Logo oder ein Chart ist.

import Vision
import CoreGraphics

enum ImageSense {
    struct Result { var labels: [String] = []; var ocr: String = ""; var barcode: String = "" }

    /// Lädt die Vision-Modelle einmal vor (der erste Aufruf dauert sonst ~3 s).
    static func prewarm() {
        Task.detached(priority: .background) {
            let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            if let img = ctx?.makeImage() { _ = run(img) }
        }
    }

    /// Schnell (typisch < 150 ms). Läuft im Hintergrund.
    static func analyze(_ img: CGImage) async -> Result {
        await Task.detached(priority: .userInitiated) { run(img) }.value
    }

    private static func run(_ img: CGImage) -> Result {
        var out = Result()
        let classify = VNClassifyImageRequest()
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .fast
        text.recognitionLanguages = L10n.isGerman ? ["de-DE", "en-US"] : ["en-US", "de-DE"]
        text.usesLanguageCorrection = false
        let codes = VNDetectBarcodesRequest()
        codes.symbologies = [.qr, .aztec, .dataMatrix]
        let handler = VNImageRequestHandler(cgImage: img, options: [:])
        try? handler.perform([classify, text, codes])
        out.barcode = codes.results?.compactMap(\.payloadStringValue).first ?? ""
        out.labels = (classify.results ?? [])
            .filter { $0.confidence > 0.25 }
            .prefix(8).map(\.identifier)
        out.ocr = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: " ").prefix(500).description
        return out
    }
}
