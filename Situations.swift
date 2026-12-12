// Simsala – erst verstehen, WAS gezeigt wird, dann vorschlagen, was ein Mensch als Nächstes tun würde.
//
// Reihenfolge (aus 160 simulierten Fällen abgeleitet):
//   1. Sicherheit (IBAN, Karte, Passwort)   → nur lokale Aktionen, nichts geht an Claude
//   2. System (Dock, Icons, Buttons)        → erklären, nie auslösen
//   3. Bild (Logo, Essen, Reise, Produkt …) → Bildaktionen; „Zusammenfassen“ gibt es hier nie
//   4. Seiten-Typ (Rezept, Shop, Hotel …)    → was man dort typischerweise vorhat
//   5. Kurzer Text = Entität (Adresse, Link, Name …) → die eine naheliegende Handlung
//   6. Sonst: normaler Text → Regel-Katalog (Zusammenfassen nur bei langem Text)
// Die Seite (URL, Titel) reichert nur an – Gegenstand ist immer die Auswahl.

import Foundation

struct Situation {
    let id: String
    let hint: String              // für Claude Haiku: was das ist
    let chips: [QuickAction]      // die 3 Vorschläge
    var alts: [QuickAction] = []  // weitere gute Optionen (Haiku darf tauschen)
    var sensitive = false         // true → nichts an Claude schicken, auch nicht zur Auswahl
}

enum Situations {
    // MARK: Bausteine
    static func ask(_ id: String, _ title: String, _ icon: String, _ prompt: String) -> QuickAction {
        QuickAction(id: id, title: title, icon: icon, prompt: prompt)
    }
    static func nat(_ id: String, _ title: String, _ icon: String, _ what: String) -> QuickAction {
        QuickAction(id: id, title: title, icon: icon, prompt: "", kind: .native(what))
    }
    // Native Standard-Aktionen
    static let saveImage = nat("n_save", "Bild sichern", "square.and.arrow.down", "save_image")
    static let copyImage = nat("n_copyimg", "Bild kopieren", "doc.on.doc", "copy_image")
    static let copyText = nat("n_copy", "Kopieren", "doc.on.doc", "copy_text")
    static let share = nat("n_share", "Teilen", "square.and.arrow.up", "share")
    static let lens = nat("n_lens", "Ähnliche suchen", "camera.viewfinder", "lens")
    static func later(_ folder: String, _ title: String = "Für später") -> QuickAction {
        nat("n_later_" + folder, title, "bookmark", "later:" + folder)
    }
    static func open(_ id: String, _ title: String, _ icon: String, _ template: String) -> QuickAction {
        nat(id, title, icon, "open:" + template)
    }
    static let event = QuickAction(id: "make_event", title: "Termin eintragen", icon: "calendar.badge.plus", prompt: "", kind: .event)
    static let reminder = QuickAction(id: "make_reminder", title: "Erinnerung", icon: "checklist", prompt: "", kind: .reminder)

    static let searchTools = ask("search_tools", "Intern erwähnt?", "magnifyingglass",
        "Durchsuche mit meinen Connectoren (Slack, Gmail, Google Drive, Notion, Asana) alles zu dem, was ich gezeigt habe. Nenne die letzten Treffer mit Datum, Person und Fundort. Nur lesen, nichts erfinden – wenn nichts da ist, sag das.")

    // MARK: Erkennung

    static func detect(_ s: ContextSignals) -> Situation? {
        if let x = sensitive(s) { return x }
        if let x = system(s) { return x }
        if let x = image(s) { return x }
        if let x = page(s) { return x }
        if let x = entity(s) { return x }
        if let x = link(s) { return x }
        if let x = shortText(s) { return x }
        return nil
    }

    // 1. Sicherheit
    static func sensitive(_ s: ContextSignals) -> Situation? {
        if s.isEditable && (s.has("passwort", "password", "kennwort", "pin ") || s.role == "AXSecureTextField") {
            return Situation(id: "password", hint: "Passwortfeld – nie auslesen", chips: [
                ask("pw_real", "Seite echt?", "checkmark.shield", "Ist diese Website die echte Seite des Dienstes, oder gibt es Phishing-Merkmale? Prüfe NUR die Domain und den Seitentitel, nicht das Feld."),
                nat("n_passwords", "Passwörter-App", "key", "open:file:///System/Applications/Passwords.app"),
                ask("pw_rules", "Passwort-Regeln", "list.bullet", "Welche Passwort-Regeln nennt die Seite neben dem Feld? Fasse sie kurz zusammen.")
            ])
        }
        switch s.entity {
        case .iban:
            return Situation(id: "iban", hint: "IBAN", chips: [
                nat("n_copy_iban", "IBAN kopieren", "doc.on.doc", "copy_iban"),
                nat("n_check_iban", "IBAN prüfen", "checkmark.shield", "check_iban"),
                reminder], sensitive: true)
        case .card:
            return Situation(id: "card", hint: "Kartennummer", chips: [copyText], sensitive: true)
        default: return nil
        }
    }

    // 2. Systemoberfläche & kleine Bedienelemente
    static func system(_ s: ContextSignals) -> Situation? {
        if s.bundle == "com.apple.dock" || s.role == "AXDockItem" {
            let app = s.label.isEmpty ? "diese App" : s.label
            return Situation(id: "dock", hint: "App-Symbol im Dock", chips: [
                ask("app_explain", "App erklären", "app", "Was ist \(app)? Zweck und die 3 nützlichsten Funktionen, kurz."),
                ask("app_keys", "Tastenkürzel", "command", "Die 8 wichtigsten Tastenkürzel für \(app) auf dem Mac, als kurze Tabelle."),
                ask("app_reviews", "Alternativen", "star", "Welche Alternativen zu \(app) gibt es? 3 Optionen mit Stärken, gern mit Link zu \(Edition.reviews).")
            ])
        }
        let tiny = s.size.width > 0 && s.size.width <= 48 && s.size.height <= 48
        if (s.isControl || (s.isImage && tiny)) && s.subject.count <= 25 {
            return Situation(id: "control", hint: "Bedienelement/Icon: \(s.label)", chips: [
                ask("ctl_what", "Was macht das?", "questionmark.circle", "Was macht dieses Bedienelement in \(s.app.isEmpty ? "dieser App" : s.app)? Kurz, und wann man es nutzt. Nicht auslösen."),
                ask("ctl_keys", "Tastenkürzel", "command", "Gibt es für diese Funktion ein Tastenkürzel? Wenn ja nenne es, plus 3 verwandte Kürzel dieser App."),
                copyImage])
        }
        return nil
    }

    // 3. Bilder (Element ist ein Bild, oder Bereich ohne nennenswerten Text)
    static func isPicture(_ s: ContextSignals) -> Bool {
        if s.isEditable || s.isControl { return false }
        if s.isImage { return true }
        if !s.barcode.isEmpty { return true }
        // Bereich ohne Text: nur in Apps, in denen man Bilder anschaut – ein Wetter-Widget ist kein Urlaubsfoto.
        let viewer = s.app("chrome", "safari", "arc", "firefox", "edge", "brave", "opera", "dia", "fotos", "photos", "vorschau", "preview",
                           "finder", "slack", "whatsapp", "telegram", "messages", "nachrichten", "mail", "pinterest", "instagram") || !s.host.isEmpty
        let textless = s.text.trimmingCharacters(in: .whitespacesAndNewlines).count < 25
        return viewer && textless && !s.labels.isEmpty
    }

    static func image(_ s: ContextSignals) -> Situation? {
        guard isPicture(s) else { return nil }
        let alt = s.label.trimmingCharacters(in: .whitespaces)
        let altHint = alt.isEmpty ? "" : " (Alt-Text: \(alt))"

        // QR-Code
        if !s.barcode.isEmpty {
            return Situation(id: "qr", hint: "QR-Code: \(s.barcode)", chips: [
                nat("n_qr", "QR-Inhalt zeigen", "qrcode", "show_barcode"),
                ask("qr_check", "Link prüfen", "checkmark.shield", "Dieser QR-Code führt zu: \(s.barcode). Ist das Ziel seriös? Prüfe Domain, Weiterleitungen und typische Phishing-Muster – öffne nichts. Urteil: sicher, unklar oder meiden."),
                nat("n_copy_qr", "Inhalt kopieren", "doc.on.doc", "copy_barcode")])
        }
        // Diagramm / Chart (vor der Text-Regel: Charts haben oft viel Beschriftung)
        if s.seen("chart", "diagram", "graph") {
            return Situation(id: "chart", hint: "Diagramm", chips: [
                ask("chart_read", "Was zeigt das?", "chart.xyaxis.line", "Was zeigt dieses Diagramm? Kernaussage in 2 Sätzen, dann die wichtigsten Werte. Keine Kausalität behaupten."),
                ask("chart_data", "Zahlen auslesen", "tablecells", "Lies alle Datenpunkte aus dem Diagramm als Tabelle aus (Markdown), so genau wie möglich."),
                ask("chart_source", "Quelle finden", "magnifyingglass", "Finde die Originalquelle dieser Grafik (Studie, Herausgeber, Datum, Stichprobe) mit Link.")],
                alts: [saveImage])
        }
        // Bild mit viel Text (Screenshot eines Posts, Infografik, Meme)
        if s.ocr.count >= 25 && !s.seen("food", "beach", "mountain", "animal") {
            let post = s.ocr.contains("@") || s.seen("screenshot")
            return Situation(id: "textimage", hint: "Bild mit Text (Screenshot/Infografik): \(s.ocr.prefix(80))", chips: [
                post ? ask("img_original", "Original finden", "magnifyingglass", "Das ist ein Screenshot eines Posts. Finde das Original (Link), prüfe Datum und ob er echt ist, und gib den Kontext.")
                     : ask("img_read", "Was steht da?", "text.viewfinder", "Was steht auf diesem Bild und was ist die Kernaussage? 2–3 Sätze."),
                ask("img_factcheck", "Faktencheck", "checkmark.shield", "Stimmt die Kernaussage auf diesem Bild? Prüfe mit 2–3 seriösen Quellen. Urteil: stimmt, teilweise, falsch."),
                nat("n_copy_ocr", "Text kopieren", "doc.on.doc", "copy_ocr")],
                alts: [saveImage])
        }

        // Logo: kleines Bild, Alt-Text „logo“ oder Name, kaum Text
        let logoSize = s.size.width > 0 && s.size.width <= 340 && s.size.height <= 160
        let wide = s.size.height > 0 && s.size.width / s.size.height >= 2
        if s.has("logo") || (logoSize && s.isImage && (s.seen("logo", "symbol", "sign", "text") || (alt.count > 1 && alt.count <= 30 && s.labels.isEmpty) || (wide && s.labels.isEmpty))) {
            return Situation(id: "logo", hint: "Logo/Marke\(altHint)", chips: [
                ask("brand_check", "Firma checken", "building.2", "Welche Firma/Marke zeigt dieses Logo\(altHint)? 3 Zeilen: was sie macht, wie groß, eine aktuelle News. Wenn unsicher, sag es."),
                nat("n_save_logo", "Logo sichern", "square.and.arrow.down", "save_image"),
                searchTools],
                alts: [ask("brand_svg", "Logo als SVG", "scribble", "Finde die offizielle Quelle für dieses Logo (Pressekit, Brand-Seite, Wikimedia) und gib mir den direkten Link."), copyImage])
        }
        // Karte
        if s.seen("map") {
            return Situation(id: "map", hint: "Landkarte", chips: [
                ask("map_where", "Welcher Ort?", "mappin.and.ellipse", "Welcher Ort ist auf dieser Karte zu sehen? Gib den Namen und einen Google-Maps-Link."),
                ask("map_route", "Route planen", "car", "Plane die Anreise zu dem Ort auf dieser Karte ab meinem Standort (ÖPNV und Auto; kennst du ihn nicht, frag kurz nach) und gib einen Google-Maps-Routenlink."),
                share])
        }
        // Essen
        if s.seen("food", "dessert", "dish", "meal", "pizza", "pasta", "salad", "cake", "burger", "sushi", "bread", "soup", "breakfast", "baked_goods") {
            return Situation(id: "food", hint: "Foto von Essen", chips: [
                ask("food_recipe", "Rezept finden", "fork.knife", "Welches Gericht ist das? Gib mir ein passendes Rezept für 2 Personen: Zutatenliste mit Mengen, dann die Schritte. Max. 30 Minuten, wenn möglich."),
                ask("food_where", "Wo gibt's das?", "mappin.and.ellipse", "Gibt es auf der Seite einen Restaurantnamen oder Ort? Dann nenne ihn mit Google-Maps-Link. Sonst: 3 Orte in meiner Nähe, wo man so etwas bekommt, je mit Maps-Link."),
                later("Food", "Für später")],
                alts: [ask("food_macros", "Nährwerte", "flame", "Schätze grob kcal und Protein pro Portion und nenne eine leichtere Variante. Sachlich, ohne Diät-Tipps."),
                       ask("food_similar", "Ähnliche Rezepte", "square.grid.2x2", "3 ähnliche Rezepte (z. B. schneller, vegetarisch, leichter), je mit Link.")])
        }
        if s.seen("drink", "cocktail", "coffee", "wine", "beer") {
            return Situation(id: "drink", hint: "Getränk", chips: [
                ask("drink_recipe", "Selbst machen", "wineglass", "Was ist das für ein Getränk? Gib mir das Rezept (Zutaten mit Mengen, Schritte)."),
                ask("drink_where", "Wo gibt's das?", "mappin.and.ellipse", "Gibt es auf der Seite einen Ort oder eine Bar? Dann nenne sie mit Maps-Link, sonst 3 passende Bars in meiner Nähe."),
                later("Food")])
        }
        // Reise & Orte
        if s.seen("beach", "ocean", "sea", "shore", "coast", "island", "mountain", "hill", "lake", "river", "waterfall", "snow", "cityscape", "skyline",
                  "building", "structure", "monument", "landmark", "church", "castle", "bridge", "tower", "harbour", "pool", "desert", "forest", "canyon", "sunset", "landscape", "palm_tree") {
            return Situation(id: "travel", hint: "Foto von einem Ort (Urlaub/Reise)", chips: [
                ask("place_where", "Wo ist das?", "mappin.and.ellipse", "Wo ist das? Nutze zuerst Ortsangaben/Location-Tag und Text auf der Seite, dann das Bild. Gib Ort, Land, wie sicher du bist (hoch/mittel/niedrig) und einen Google-Maps-Link."),
                ask("place_flights", "Flüge suchen", "airplane", "Bestimme den Ort auf dem Bild (Location-Tag und Text auf der Seite zuerst). Dann: wie komme ich von meinem Standort hin? Gib mir einen Google-Flights-Link (https://www.google.com/travel/flights?q=Flüge%20nach%20<Ziel>), typische Preise und Flugdauer. Unter ca. 700 km schlag lieber die Bahn vor (Link zu bahn.de)."),
                later("Reise", "Reiseidee merken")],
                alts: [ask("place_season", "Beste Reisezeit", "sun.max", "Wann ist die beste Reisezeit für diesen Ort? Wetter, Andrang, Preise – kurz."),
                       ask("place_trip", "Trip planen", "map", "Plane einen kompakten 3-Tage-Trip zu diesem Ort: Viertel, Essen, ein Insider-Tipp, Anreise von meinem Standort."),
                       share])
        }
        // Produktbild im Shop
        if s.site("amazon.", "zalando", "otto.de", "idealo", "mediamarkt", "saturn.de", "galaxus", "ikea.com", "etsy.com", "ebay.", "aboutyou", "asos", "apple.com/de/shop", "shop.") {
            return Situation(id: "product_img", hint: "Produktfoto im Shop" + altHint, chips: [
                ask("prod_cheaper", "Günstiger finden", "eurosign", "Finde genau dieses Produkt\(altHint) günstiger (neu, refurbished, gebraucht). Tabelle: Anbieter, Preis, Link. Nur seriöse Shops."),
                ask("prod_reviews", "Reviews checken", "star.leadinghalf.filled", "Was sagen echte Testberichte und Nutzer zu diesem Produkt\(altHint)? Top-3-Mängel, Fazit in 3 Zeilen."),
                later("Merkliste", "Merken")], alts: [lens, nat("n_price_remind", "Preis-Reminder", "bell", "remind_later")])
        }
        if s.seen("headphones", "electronics", "computer", "laptop", "phone", "watch", "camera", "jewelry", "bottle", "cosmetics", "product", "toy", "bicycle") {
            return Situation(id: "product_seen", hint: "Produkt auf einem Foto", chips: [
                ask("prod_find", "Produkt finden", "magnifyingglass", "Welches Produkt ist das genau (Marke, Modell)? Mit Shop-Link und Preisspanne. Wenn unsicher, sag es."),
                ask("prod_dupes", "Günstige Dupes", "eurosign", "3 günstigere Alternativen zu diesem Produkt, mit Preis und Link."),
                later("Merkliste", "Merken")], alts: [lens])
        }
        // Mode, Möbel, Produkte
        if s.seen("clothing", "shirt", "dress", "jacket", "coat", "jeans", "sneaker", "shoes", "footwear", "bag", "handbag", "hat", "sunglasses") {
            return Situation(id: "fashion", hint: "Kleidung/Outfit", chips: [
                ask("look_find", "Look finden", "tshirt", "Welche Teile sind zu sehen? Bestimme Marke/Modell so gut es geht und gib Shop-Links. Bewerte nie Körper oder Aussehen."),
                ask("look_dupes", "Günstige Dupes", "eurosign", "3 günstigere Alternativen zu diesem Teil/Look, mit Preis und Link."),
                later("Merkliste", "Merken")], alts: [lens])
        }
        if s.seen("furniture", "sofa", "chair", "table", "lamp", "bed", "bedroom", "living_room", "kitchen", "interior", "shelf", "rug") {
            return Situation(id: "interior", hint: "Möbel/Einrichtung", chips: [
                ask("interior_find", "Möbel finden", "sofa", "Welche Möbel/Leuchten sind zu sehen? Hersteller und Modell, wenn erkennbar, mit Link und Preisspanne."),
                ask("interior_style", "Stil nachbauen", "paintpalette", "Wie heißt dieser Einrichtungsstil? Nenne 5 Kernteile mit Preisspanne, um ihn nachzubauen."),
                later("Interior", "Ins Moodboard")], alts: [lens])
        }
        if s.seen("car", "vehicle", "automobile", "sports_car", "motorcycle") {
            return Situation(id: "car", hint: "Auto/Fahrzeug", chips: [
                ask("car_model", "Welches Modell?", "car", "Welches Auto ist das? Marke, Modell, ungefähres Baujahr und Neupreis. Kennzeichen ignorieren."),
                ask("car_used", "Gebraucht-Preise", "eurosign", "Was kostet dieses Modell gebraucht? Realistische Spanne und ein Such-Link bei mobile.de."),
                ask("car_weak", "Schwachstellen", "wrench.and.screwdriver", "Typische Schwachstellen und Unterhaltskosten dieses Modells, ehrlich und kurz.")])
        }
        if s.seen("dog", "cat", "bird", "animal", "horse", "fish", "insect", "mammal") {
            return Situation(id: "animal", hint: "Tier", chips: [
                ask("animal_kind", "Welche Art?", "pawprint", "Welche Tierart bzw. Rasse ist das? Mit Sicherheitsgrad und 2 Sätzen dazu."),
                saveImage, share])
        }
        if s.seen("plant", "flower", "houseplant", "tree", "succulent") {
            return Situation(id: "plant", hint: "Pflanze", chips: [
                ask("plant_kind", "Welche Pflanze?", "leaf", "Welche Pflanze ist das? Mit Sicherheitsgrad."),
                ask("plant_care", "Pflegetipps", "drop", "Pflegetipps für diese Pflanze: Licht, Gießen, typische Fehler – kurz."),
                ask("plant_toxic", "Giftig?", "exclamationmark.triangle", "Ist diese Pflanze giftig für Katzen, Hunde oder Kinder?")])
        }
        if s.seen("art", "painting", "sculpture", "drawing", "illustration") {
            return Situation(id: "art", hint: "Kunstwerk/Illustration", chips: [
                ask("art_which", "Welches Werk?", "paintpalette", "Welches Werk ist das? Künstler, Titel, Jahr und 2 Sätze Kontext. Wenn unsicher, sag es."),
                ask("art_more", "Mehr davon", "square.grid.2x2", "3 ähnliche Künstler oder Werke, die mir gefallen könnten."),
                saveImage])
        }
        if s.seen("people", "person", "adult", "child", "baby", "crowd", "portrait", "selfie", "face") {
            let named = !alt.isEmpty && alt.split(separator: " ").count <= 4 && !alt.lowercased().contains("bild")
            if named {
                return Situation(id: "person_named", hint: "Foto einer Person, laut Seite: \(alt)", chips: [
                    ask("person_who", "Wer ist das?", "person.text.rectangle", "Laut Seite ist das \(alt). Berufliche Einordnung: Rolle, Firma, wofür bekannt. Keine Gesichtserkennung, keine Privatinfos."),
                    searchTools, saveImage])
            }
            return Situation(id: "people", hint: "Foto mit Menschen (keine Gesichtserkennung)", chips: [
                ask("people_caption", "Caption-Ideen", "text.quote", "Schreib 3 kurze Caption-Ideen zu diesem Foto (locker, ohne Personen zu benennen)."),
                saveImage, share])
        }
        // Unklar → Was ist das?
        return Situation(id: "photo", hint: "Bild" + altHint, chips: [
            ask("img_what", "Was ist das?", "eye", "Was ist auf dem Bild zu sehen? 2–3 Sätze, mit Sicherheitsgrad – nicht raten."),
            lens, saveImage], alts: [copyImage, share])
    }

    // 4. Seitentyp: was man auf dieser Art Seite vorhat (nur wenn die Auswahl dazu passt)
    static func page(_ s: ContextSignals) -> Situation? {
        let recipeHost = s.site("chefkoch", "lecker.de", "eatsmarter", "kitchenstories", "essen-und-trinken", "einfachbacken", "allrecipes", "bbcgoodfood", "ndr.de/ratgeber/kochen", "rezept", "recipe", "kochbar", "springlane", "hellofresh", "zuckerjagdwurm", "gaumenfreundin")
        let recipeText = s.count(["zutaten", "zubereitung", "portionen", " el ", " tl ", " g mehl", "backofen", "ingredients", "preheat", "servings", "prise salz"]) >= 2
        if recipeHost || recipeText {
            return Situation(id: "recipe", hint: "Rezept", chips: [
                nat("n_shopping", "Einkaufsliste", "cart", "shopping"),
                later("Rezepte", "Rezept speichern"),
                ask("recipe_similar", "Ähnliche Rezepte", "square.grid.2x2", "3 ähnliche Rezepte: eins schneller, eins leichter, eins vegetarisch – je mit Link und 1 Satz.")],
                alts: [ask("recipe_portions", "Portionen ändern", "person.2", "Rechne das Rezept auf 2 Personen um (Zutatenliste mit neuen Mengen)."),
                       ask("recipe_clean", "Nur das Rezept", "list.bullet", "Gib nur Zutaten und Schritte aus, ohne Geschichte und Werbung."),
                       ask("recipe_swap", "Zutat ersetzen", "arrow.2.squarepath", "Welche Zutaten kann ich hier ersetzen (z. B. vegetarisch, ohne Laktose), ohne dass es schlechter wird?")])
        }
        if s.site("booking.com/hotel", "airbnb.", "hotels.com", "expedia", "trivago", "holidaycheck") {
            return Situation(id: "hotel", hint: "Unterkunft", chips: [
                ask("hotel_price", "Preise checken", "eurosign", "Finde dieselbe Unterkunft für dieselben Daten bei anderen Portalen und direkt beim Hotel. Tabelle: Anbieter, Preis, Link."),
                ask("hotel_reviews", "Bewertungen kurz", "star.leadinghalf.filled", "Fasse die Bewertungen zusammen: 3 Pro, 3 Contra, Red Flags (Lärm, versteckte Gebühren)."),
                ask("hotel_where", "Lage checken", "mappin.and.ellipse", "Wie ist die Lage? Entfernung zu Zentrum/Strand/ÖPNV und ein Google-Maps-Link.")],
                alts: [later("Reise", "Merken")])
        }
        if s.site("amazon.", "zalando", "otto.de", "idealo", "mediamarkt", "saturn.de", "galaxus", "ikea.com", "etsy.com", "ebay.", "kleinanzeigen", "aboutyou", "asos", "apple.com/de/shop", "shop.") && !s.isLong {
            return Situation(id: "product", hint: "Produkt im Shop", chips: [
                ask("prod_cheaper", "Günstiger finden", "eurosign", "Finde genau dieses Produkt günstiger (neu, refurbished, gebraucht). Tabelle: Anbieter, Preis, Link. Nur seriöse Shops."),
                ask("prod_reviews", "Reviews checken", "star.leadinghalf.filled", "Was sagen echte Testberichte und Nutzer? Top-3-Mängel, Fake-Review-Hinweise, Fazit in 3 Zeilen."),
                later("Merkliste", "Merken")],
                alts: [nat("n_price_remind", "Preis-Reminder", "bell", "remind_later"), lens])
        }
        if s.site("google.com/maps", "maps.google", "maps.apple") || s.app("karten", "maps") {
            return Situation(id: "place", hint: "Ort/Restaurant auf der Karte", chips: [
                ask("place_info", "Lohnt sich das?", "star", "Was ist das für ein Ort? Was sagen die Bewertungen, was sollte man bestellen bzw. wissen, Reservierung nötig?"),
                nat("n_share_place", "Teilen", "square.and.arrow.up", "share"),
                later("Orte", "Merken")])
        }
        if s.site("youtube.com/watch", "vimeo.com/", "loom.com/share") && !s.isLong {
            return Situation(id: "video", hint: "Video", chips: [
                ask("video_points", "In 5 Punkten", "play.rectangle", "Worum geht es in diesem Video? 5 Kernaussagen aus Titel, Beschreibung, Kapiteln oder Transkript – sag dazu, worauf du dich stützt."),
                later("Watchlist", "Später ansehen"),
                nat("n_copy_url", "Link kopieren", "link", "copy_url")])
        }
        return nil
    }

    // 5. Kurzer Text, der etwas Bestimmtes ist
    static func entity(_ s: ContextSignals) -> Situation? {
        guard let e = s.entity else { return nil }
        let t = s.subject
        switch e {
        case .url:
            return Situation(id: "url", hint: "Link/URL", chips: [
                nat("n_open_url", "Link öffnen", "safari", "open_text_url"),
                ask("url_preview", "Vorab lesen", "doc.text.magnifyingglass", "Ruf \(t) ab und gib mir die 3 Kernaussagen der Seite, ohne dass ich sie öffnen muss."),
                copyText])
        case .email:
            return Situation(id: "email", hint: "E-Mail-Adresse", chips: [
                open("n_mail", "Mail schreiben", "envelope", "mailto:{text}"),
                ask("mail_history", "Letzte Mails", "tray.full", "Suche in meinem Gmail nach Mails von/an \(t) und nenne die letzten 5 Threads mit je 1 Zeile."),
                copyText])
        case .phone:
            return Situation(id: "phone", hint: "Telefonnummer", chips: [
                open("n_call", "Anrufen", "phone", "tel:{digits}"),
                copyText,
                ask("phone_who", "Wem gehört das?", "questionmark.circle", "Gehört die Nummer \(t) zu einer Firma? Gibt es Spam-Hinweise? Nur öffentliche Infos, keine Privatpersonen recherchieren.")])
        case .address:
            return Situation(id: "address", hint: "Adresse", chips: [
                open("n_maps", "In Maps öffnen", "map", "https://www.google.com/maps/search/?api=1&query={text}"),
                open("n_route", "Route planen", "car", "https://www.google.com/maps/dir/?api=1&destination={text}"),
                copyText])
        case .tracking:
            return Situation(id: "tracking", hint: "Sendungsnummer", chips: [
                open("n_track", "Sendung prüfen", "shippingbox", "https://parcelsapp.com/de/tracking/{digits}"),
                reminder, copyText])
        case .price:
            return Situation(id: "price", hint: "Preis", chips: [
                ask("price_check", "Preis-Check", "eurosign", "Ist \(t) für das Produkt auf dieser Seite ein guter Preis? Vergleiche mit 3 anderen Anbietern, mit Links."),
                later("Merkliste", "Merken"), copyText])
        case .date:
            return Situation(id: "date", hint: "Datum", chips: [
                event,
                ask("date_cal", "Kalender prüfen", "calendar", "Was steht an diesem Tag (\(t)) schon in meinem Kalender? Gibt es Konflikte?"),
                reminder])
        case .hashtag:
            return Situation(id: "hashtag", hint: "Hashtag", chips: [
                ask("tag_check", "Hashtag-Check", "number", "Wofür wird \(t) genutzt, wie groß ist er, ist er im Trend und taugt er für eine Brand?"),
                open("n_tag_ig", "Auf Instagram", "camera", "https://www.instagram.com/explore/tags/{tag}/"),
                copyText])
        case .handle:
            return Situation(id: "handle", hint: "Account-Name", chips: [
                open("n_profile", "Profil öffnen", "person.crop.circle", s.site("x.com", "twitter.com") ? "https://x.com/{tag}" : s.site("tiktok") ? "https://www.tiktok.com/@{tag}" : "https://www.instagram.com/{tag}/"),
                ask("handle_who", "Wer ist das?", "person.text.rectangle", "Wer steckt hinter dem Account \(t)? Berufliche/öffentliche Einordnung, Reichweite, Themen. Keine Privatinfos."),
                copyText])
        case .emoji:
            return Situation(id: "emoji", hint: "Emoji", chips: [
                ask("emoji_explain", "Was heißt das?", "face.smiling", "Was bedeutet das Emoji \(t) – auch wie es Gen Z benutzt? Kurz."),
                copyText,
                ask("emoji_alts", "Ähnliche Emojis", "square.grid.2x2", "5 Alternativen zu \(t) mit ihrer Nuance.")])
        case .person:
            return Situation(id: "person", hint: "Personenname", chips: [
                ask("person_who", "Wer ist das?", "person.text.rectangle", "Wer ist \(t)? Nur berufliche Einordnung: Rolle, Firma, wofür bekannt. Keine Privatinfos."),
                searchTools,
                ask("person_mails", "Letzte Mails", "tray.full", "Suche in meinem Gmail nach Mails von/an \(t): die letzten 5 Threads mit je 1 Zeile.")])
        case .org:
            return Situation(id: "org", hint: "Firmenname", chips: [
                ask("org_check", "Firma checken", "building.2", "Steckbrief \(t): Geschäftsmodell, Größe, 2 aktuelle News mit Quelle. Max. 8 Zeilen."),
                searchTools,
                ask("org_reviews", Edition.reviewsChip, "star", "Gibt es \(t) bzw. deren Software auf \(Edition.reviews)? Bewertung, Alternativen und Link.")])
        case .iban, .card: return nil
        }
    }

    // Link mit kurzem Text (Teaser, Navigation)
    static func link(_ s: ContextSignals) -> Situation? {
        guard s.role == "AXLink" || !s.link.isEmpty, !s.isLong else { return nil }
        let target = s.link.isEmpty ? "das Linkziel" : s.link
        let pricing = s.has("preis", "pricing", "tarif", "plans", "kosten")
        return Situation(id: "link", hint: "Link: \(target)", chips: [
            pricing ? ask("link_prices", "Preise auslesen", "eurosign", "Ruf \(target) ab und bau mir eine kurze Tarif-Tabelle (Plan, Preis, Wichtigstes).")
                    : ask("link_preview", "Vorab lesen", "doc.text.magnifyingglass", "Ruf \(target) ab und gib mir die 3 Kernaussagen, damit ich nicht klicken muss."),
            nat("n_later_link", "Für später", "bookmark", "later:Leseliste"),
            nat("n_copy_link", "Link kopieren", "link", "copy_link")])
    }

    // 6. Kurzer Begriff (1–3 Wörter, kein Satz)
    static func shortText(_ s: ContextSignals) -> Situation? {
        let t = s.subject
        guard !s.isEditable, !t.isEmpty, t.count <= 40, s.words <= 3, !t.contains("?"), s.link.isEmpty, !t.contains(where: \.isNumber) else { return nil }
        if s.role == "AXLink" { return nil }
        let foreign = s.looksEnglish || t.range(of: #"\p{Han}|\p{Hiragana}|\p{Katakana}|\p{Cyrillic}|\p{Arabic}"#, options: .regularExpression) != nil
        return Situation(id: "term", hint: "Kurzer Begriff", chips: [
            ask("term_explain", "Begriff erklären", "lightbulb", "Erklär „\(t)“ kurz: Definition, wofür man es braucht, ein Beispiel. Bezieh dich auf den Zusammenhang auf der Seite."),
            foreign ? ask("term_translate", "Übersetzen", "globe", "Übersetze „\(t)“ ins Deutsche, mit Bedeutung im Kontext.")
                    : ask("term_example", "Beispiel zeigen", "text.magnifyingglass", "Zeig mir ein konkretes Beispiel für „\(t)“ aus der Praxis (gern Marketing)."),
            searchTools])
    }
}
