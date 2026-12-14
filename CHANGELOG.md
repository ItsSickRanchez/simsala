# Changelog

All notable changes to Simsala. Format based on [Keep a Changelog](https://keepachangelog.com/), versions follow [Semantic Versioning](https://semver.org/).

## [1.30.0] – 2026-12-14

### Fixed
- Permission switch on, checkmark never green: when the app's signature changed (new ad-hoc build, other certificate), macOS kept the old Accessibility/Screen Recording entry, which no longer applied. Simsala now removes its own stale entries at launch when its signature changed, and setup shows a "Repair" button if a permission hasn't arrived after 15 seconds (removes the entry and asks again).
- Menu bar icon hidden on first launch: Simsala now checks whether its icon is actually visible. If a menu bar manager (iBar, Bartender, Ice, Hidden Bar, Dozer) or the camera notch hides it, it explains what to do once; with iBar it can set itself to "always show".

### Changed
- `build.sh` never signs ad hoc silently: if `SIGN_ID` is missing it uses another code-signing certificate on the Mac, so permissions survive updates. `SIGN_ID` from the command line overrides `build.env`.
- `build.sh` installs to `/Applications` (Spotlight finds it there; `~/Applications` only without write access) and removes the copy in the other folder.

## [1.29.2] – 2026-12-14

### Fixed
- Personalisation (`brain.json`) is re-read when it changes on disk, so data merged in from another Mac is kept instead of being overwritten by the running app.

## [1.29.1] – 2026-12-14

### Fixed
- "Find a time" sometimes found nothing ("Keine freien Slots gefunden") although Google Calendar was connected – likely when the connector was still connecting while several processes started at once. The search now tells Claude to wait for the calendar tools, retries once automatically with a fresh process (read-only, so safe) and logs every failure with Claude's answer to `kalender.log`. Booking is never retried automatically (no double events or invites).

## [1.29.0] – 2026-12-14

### Changed
- Pre-started Claude Code processes for chat and skills: one waits while you hover or when the popup opens, so the first answer starts in under a second instead of ~2 s (measured: chat 2.1 → 0.8 s, skill 2.2 → 0.6 s to first word). A warm process is only used if it was started with exactly the same arguments (model, effort, system prompt, tools) and is younger than 5 minutes – otherwise a fresh one starts, so answers are identical. At most one per kind; idle ones use no tokens and are cleaned up after 5 minutes.

## [1.28.2] – 2026-12-14

### Changed
- "Find a time" is much faster: the search starts as soon as the popup offers it (not on click), Claude Code with your connectors is pre-started while you hover a meeting request, known people's emails are remembered locally (`personen.json`) and colleagues' addresses are checked directly against the calendar instead of searching Slack/Gmail first. Booking a slot reuses a pre-started process.

## [1.28.1] – 2026-12-14

### Fixed
- Meeting requests in subordinate clauses ("…ob wir diese Woche deine Skill Session machen könnten?") are now recognised. Chat timestamps ("Today at 3:48 PM") no longer count as a proposed time.

### Changed
- Meeting detection is typo-tolerant ("Können wri man trmin machen?" → find a time) and knows many more paraphrases ("Bock auf nen Kaffee?", "Gespräch diese Woche?", "Meld dich, wenn du Zeit hast"). Where no rule fits, Claude always gets "Find a time" as an option and decides by meaning.

## [1.28.0] – 2026-12-14

### Added
- "Find a time": when a message asks for a meeting without a fixed date ("When are you free?", "Shall we talk about X?", "Let's hop on a call"), the first chip is **Find a time**. It opens a card with 3 slots in the next 7 working days where you and the other person are both free (Google Calendar free/busy via the Claude Code connector). One click books the slot in Google Calendar, optionally with invite and Google Meet link.

### Changed
- "Add to calendar" now creates the event in Google Calendar (via the Claude Code connector) instead of the default macOS calendar. Reminders stay in Apple Reminders.

## [1.27.1] – 2026-12-12

### Changed
- Thumbs up and thumbs down in the popup header. Thumbs down opens a small comment field ("What did you expect?"). Both save to `feedback.jsonl` (replaces `fehlfaelle.jsonl`) with verdict and comment.

## [1.27.0] – 2026-12-12

### Added
- Thumbs-down button in the popup header: saves the case for good (selection signals, suggestions, chat) to `~/Library/Application Support/Simsala/fehlfaelle.jsonl` on this Mac, up to 500 cases, never sensitive selections. Replayable with `--route-test`.

## [1.26.0] – 2026-12-12

### Added
- Editions built with `-D LEARN_TYPING` keep the last 200 popup chats on this Mac (`chats.jsonl`, never sensitive selections) so a nightly job can learn the user's preferences; follow-up questions in the chat also count toward learned suggestions.

## [1.25.0] – 2026-12-12

### Added
- Calendar events (calendar apps, calendar websites, screenshots of them) get AI help only: "Prep meeting", "Draft agenda" or "Talking points" for 1:1 and review talks, "Who's attending?", plus notes template and reschedule message. No more "Add to calendar" on an event that is already there.
- Local history of the last 30 selections (`~/Library/Application Support/Simsala/verlauf.jsonl`, never sensitive ones) in `--route-test` format, to replay real cases.

### Fixed
- News detection also when an app only exposes the text as the element's label (Slack messages), ignores chat timestamps, and recognizes the headline or the whole page on article pages.

## [1.24.0] – 2026-12-12

### Added
- News detection by form, on any site: article links, headlines (also lowercase, also in link previews "Source / Title / Teaser"), shared social posts and short links (X, Instagram, LinkedIn, TikTok, YouTube, Threads, Bluesky) and screenshots of posts. A new "news" situation offers the edition's news skill first, then "Read article", "What does it mean?" and "Fact check".
- Editions: `OVERLAY=/folder ./build.sh` swaps texts (`Edition.swift`), skills (`Skills.swift`), extra sources and bundled knowledge (`build.env`: `EXTRA_SOURCES`, `WISSEN_DIR`).
- Knowledge files: `~/Library/Application Support/Simsala/wissen/kontext.md` goes along with every question, matching lines from `kartei.tsv` (people, companies) are added when they appear in the selection. Updates without a new build.
- Learning from typed prompts (editions built with `-D LEARN_TYPING`): type the same thing three times in the same situation and it becomes a suggestion there.
- `--route-test cases.jsonl`: runs the suggestion routing without UI, for regression tests.

### Changed
- Must-have skills (score ≥ 8) always come first, also after personalization; never in sensitive situations.

### Fixed
- Fewer false alarms: promos, opinions, to-dos, job ads, help and shop pages, internal chat and links no longer count as news.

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
