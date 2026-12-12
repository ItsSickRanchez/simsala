// Simsala – Ausgabe-Texte. Die öffentliche Ausgabe nutzt diese Datei.
// Eine eigene Ausgabe (z. B. für eine Firma) ersetzt beim Bauen Edition.swift und Skills.swift:
//   OVERLAY=/pfad/zum/ordner ./build.sh

import Foundation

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
