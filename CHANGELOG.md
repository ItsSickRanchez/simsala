# Changelog

All notable changes to Simsala. Format based on [Keep a Changelog](https://keepachangelog.com/), versions follow [Semantic Versioning](https://semver.org/).

## [1.21.0] – 2026-12-12

### Added
- Animated multi-select: hold Space and click several things. Each one gets a frame with a number that pops in, and a thumbnail flies into a tray ("3 selected"). Release Space to ask about all of them at once.
- The pop-up shows the selected items as a small stack of thumbnails.
- Update notice: Simsala checks GitHub once a day and shows "Update available" in the menu bar menu. Can be turned off in Settings → Updates.
- The key hint at the bottom now mentions Space + click for multi-select.

## [1.20.0] – 2026-12-12

### Added
- English interface. Simsala follows your Mac's language (German → German, everything else → English). Switch it in Settings → Language.
- Claude answers in the interface language; drafted replies keep the language of the conversation.
- English "Read me first.txt" in the download.

## [1.19.0] – 2026-12-12

First public release.

### Added
- Context detection: Simsala recognizes what you point at (recipes, photos, logos, QR codes, addresses, dates, links, errors, threads …) and suggests three fitting next steps.
- One-click native actions without AI: shopping list to Apple Reminders, save for later (Obsidian or Documents), save/copy image, open in Maps, Google Lens, share.
- On-device image recognition and QR decoding with Apple Vision.
- Local checks for sensitive data (IBAN, card numbers) – never sent to Claude.
- Custom quick actions in Settings.

[1.21.0]: https://github.com/ItsSickRanchez/simsala/releases/tag/v1.21.0
[1.20.0]: https://github.com/ItsSickRanchez/simsala/releases/tag/v1.20.0
[1.19.0]: https://github.com/ItsSickRanchez/simsala/releases/tag/v1.19.0
