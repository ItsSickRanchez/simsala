// Simsala – feste Skill-Vorschläge.
// Die öffentliche Ausgabe hat keine eigenen Skills. Eine eigene Ausgabe ersetzt diese Datei per OVERLAY (siehe build.sh)
// und trägt hier ihre Skills ein: Catalog.skill("<name>", "<Chip-Titel>", "<Prompt>") { s in <Score> }.
// Ein Skill erscheint nur, wenn er installiert ist (~/.claude/skills/<name>/SKILL.md).
// Score ≥ 8 heißt: dieser Skill steht bei dieser Auswahl immer vorn (auch bei erkannter Situation); bei News reicht ≥ 4.5 für einen Platz unter den Vorschlägen.

import Foundation

enum SkillCatalog {
    static let entries: [CatalogEntry] = []
}
