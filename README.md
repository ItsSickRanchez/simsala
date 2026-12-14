<div align="center">

<img src="assets/icon.png" width="128" height="128" alt="Simsala icon">

# Simsala

**Point at it. Claude does the rest.**

A tiny macOS menu bar app that brings Claude to anything on your screen.<br>
Press a shortcut, point at a message, a photo, a recipe or an address, click – and get the next step.

[![Latest release](https://img.shields.io/github/v/release/ItsSickRanchez/simsala?label=release&color=d97757)](https://github.com/ItsSickRanchez/simsala/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/ItsSickRanchez/simsala/total?color=3e6fe0)](https://github.com/ItsSickRanchez/simsala/releases)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111113?logo=apple)](#requirements)
[![License: MIT](https://img.shields.io/github/license/ItsSickRanchez/simsala?color=2ea44f)](LICENSE)

[**Download for Mac**](https://github.com/ItsSickRanchez/simsala/releases/latest/download/Simsala.zip) · [Deutsch](README.de.md) · [Changelog](CHANGELOG.md)

<br>

<img src="assets/demo-summary.png" width="820" alt="Simsala summarizing a chat thread and drafting a reply">

</div>

> [!NOTE]
> **Unofficial.** Simsala is an independent hobby project. It is not affiliated with, endorsed by or sponsored by Anthropic. The app speaks English and German.

## Why Simsala?

Copying text into a chat window is friction. Simsala skips it: it sees *what* you're pointing at – a chat thread, a holiday photo, a QR code, an IBAN – and suggests what a human would actually do next.

| You point at … | Simsala suggests |
|---|---|
| a long chat thread | Summarize thread · Pull out to-dos · Draft a reply |
| a request with a deadline | Add to calendar · Draft a reply · Turn into a task |
| a recipe | ⚡ Shopping list · ⚡ Save recipe · Similar recipes |
| a holiday photo | Where is this? · Find flights · ⚡ Save trip idea |
| an address | ⚡ Open in Maps · ⚡ Plan route · ⚡ Copy |
| an error message | Fix the error · Explain it · Suggest a command |
| a QR code | ⚡ Show content · Check link · ⚡ Copy |

⚡ = happens right on your Mac, no AI involved (e.g. ingredients go straight into Apple Reminders).

<div align="center">
<img src="assets/demo-calendar.png" width="820" alt="Simsala turning a chat request into a calendar entry">
</div>

## Features

- **Point & click** – any element in any app: messages, images, tables, links, whole windows.
- **Smart suggestions** – three next steps that fit what you selected, not generic "summarize" buttons.
- **One-click actions** – calendar entries, reminders, shopping lists, saving to Obsidian – without leaving where you are.
- **Chat right next to it** – ask follow-ups, by typing or by voice.
- **Paste back** – answers go straight into the text field you came from.
- **Your own quick actions** – add custom prompts in Settings.
- **Local first** – images are recognized on-device with Apple Vision; sensitive data like IBANs is checked locally.

## Installation

1. [Download `Simsala.zip`](https://github.com/ItsSickRanchez/simsala/releases/latest/download/Simsala.zip), unzip it and drag **Simsala.app** into **Applications**.
2. Open it. macOS will warn you because the app isn't notarized: go to **System Settings → Privacy & Security** and click **Open Anyway** (only once).
3. The setup assistant walks you through the rest: Claude connection, Accessibility, Screen Recording, launch at login.

<details>
<summary>"Open Anyway" doesn't show up?</summary>

```bash
xattr -dr com.apple.quarantine /Applications/Simsala.app
```
</details>

### Requirements

- macOS 14 Sonoma or later (Apple silicon and Intel)
- A connection to Claude, either
  - **recommended: your own API key** from the [Claude Console](https://platform.claude.com/) – this is the route Anthropic intends for third-party tools, or
  - **[Claude Code](https://claude.com/claude-code)** installed and signed in with your Claude account. Simsala then runs the official `claude` program; it never sees or stores your sign-in. Anthropic may limit subscription use through third-party tools or bill it to usage credits – see Anthropic's [help article](https://support.claude.com/en/articles/13189465-log-in-to-your-claude-account).

## Usage

| Shortcut | Action |
|---|---|
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Space</kbd> | Start Simsala (customizable) |
| Click | Select element, chat opens next to it |
| Shortcut twice | Whole page / window |
| Drag | Select an area |
| <kbd>↑</kbd> <kbd>↓</kbd> / scroll | Grow / shrink selection |
| Hold <kbd>Space</kbd> | Select several elements |
| <kbd>esc</kbd> | Cancel / close |

## Privacy

Simsala has no server, no account, no analytics and no tracking. The developer receives no data.

- **Update check:** once a day Simsala asks GitHub's public API whether a newer version exists (a plain request with no data about you). Turn it off in Settings → Updates.
- **Sent to Claude:** only what you select or ask (text, an image crop) – via the official `claude` program or your own API key to `api.anthropic.com`. Your Claude account's terms apply.
- **Stays on your Mac:** image recognition (Apple Vision), speech recognition, checks of sensitive data like IBANs, and what Simsala learns about your habits (Settings → Simsala Brain → Forget everything).
- **API key:** stored in the macOS Keychain.
- **Other sites** (Google Maps, Lens, Flights) open in your browser only when you click such an action.

**Permissions:** Accessibility (to see what you point at), Screen Recording (crop of your selection), and optionally Microphone/Speech, Calendars and Reminders – each only for the feature you enable.

## FAQ

<details>
<summary>Does Simsala cost anything?</summary>

No. Simsala is free and open source. You pay for Claude as usual – through your API key or Claude plan.
</details>

<details>
<summary>Will it send or post things without asking?</summary>

No. Simsala only creates calendar entries, reminders and the like when you trigger them, and it never sends messages on its own – it pastes drafts into the text field, you press send.
</details>

<details>
<summary>Why isn't the app notarized?</summary>

Notarization requires a paid Apple Developer account. Simsala is a free hobby project, so it's signed ad hoc. You can read every line of code here and [build it yourself](#build-from-source).
</details>

<details>
<summary>Is there an English interface?</summary>

Yes. Simsala follows your Mac's system language: German if your Mac is set to German, English otherwise. You can switch it in Settings → Language (takes effect after a restart).
</details>

## Build from source

```bash
git clone https://github.com/ItsSickRanchez/simsala.git
cd simsala
./build.sh               # build and install to /Applications
./build.sh --no-install  # build only
```

Needs the Xcode Command Line Tools (`xcode-select --install`). macOS ties Accessibility and Screen Recording to the app's signature, so `build.sh` always signs with a fixed certificate: `SIGN_ID` (from outside or the edition's `build.env`), otherwise the first code-signing certificate on this Mac. Only if there is none it signs ad hoc – then macOS asks again after every build. To create one: Keychain Access → Certificate Assistant → Create a Certificate…, type "Code Signing". Use a specific one with `SIGN_ID="Your certificate" ./build.sh`.

**Permission switch is on, but the checkmark never turns green?** An old entry from a build with a different signature is stuck. Simsala removes such entries itself at launch when its signature changed, and setup offers a "Repair" button after 15 seconds.

**No icon in the menu bar?** Menu bar managers (iBar, Bartender, Ice …) or the camera notch hide it. Simsala checks this at launch and explains what to do – with iBar it can set itself to "always show". You can always start it with ⌃⌥ Space.

## Known limitations

- The app isn't notarized by Apple (see FAQ).
- Interface in English and German only.
- Suggestions are based on heuristics and an AI model and won't always fit.
- Simsala needs powerful permissions (Accessibility, Screen Recording). Only grant them if you trust the code – it's all here to read.
- Selected screen content is sent to Claude, i.e. to Anthropic's servers. Don't use Simsala on content you're not allowed to share.

## Third-party components

Simsala uses only Apple system frameworks (e.g. AppKit, SwiftUI, ScreenCaptureKit, Vision, Speech, EventKit, NaturalLanguage) and no third-party libraries. App logos in `logos/` belong to their respective owners (see Legal).

## Contributing

Bug reports, ideas and pull requests are welcome – see [CONTRIBUTING.md](CONTRIBUTING.md). Security issues: please use [SECURITY.md](SECURITY.md) instead of public issues.

## Legal

- **Unofficial.** Simsala is not affiliated with, endorsed by or sponsored by Anthropic, PBC.
- **Trademarks.** "Claude" and "Claude Code" are trademarks of Anthropic, PBC. Mac and macOS are trademarks of Apple Inc. App logos in `logos/` belong to their respective owners and are only used to show which app a selection is in. The MIT license covers the code in this repository only and grants no rights to third-party trademarks or logos.
- **Claude usage.** You need your own API key (recommended) or Claude account. Simsala offers no Claude sign-in of its own and doesn't route requests through other people's accounts. [Anthropic's terms](https://www.anthropic.com/legal) apply to your account.
- **AI output.** Answers and suggestions come from an AI model and can be wrong, incomplete or outdated. Check them before you rely on them, send them or act on them. Simsala gives no legal, medical, financial or other professional advice.
- **Your content, your responsibility.** You decide what you select and send to Claude. Screen content can include other people's personal data (e.g. messages from colleagues) – only send what you're allowed to share, and follow your employer's rules for AI tools.
- **Costs.** Any usage charges from Anthropic (API key or Claude plan) are between you and Anthropic. Simsala doesn't sell, resell or broker Claude access.
- **Third-party services.** Data you send to Claude is processed under Anthropic's terms and privacy policy. Links to other services (Google Maps, Lens, Flights, parcel tracking …) are subject to their own terms. Simsala has no control over and no responsibility for these services.
- **No warranty.** Provided "as is", without warranty of any kind (see [LICENSE](LICENSE)). Use at your own risk.
- **Contact.** Questions or concerns, including about trademarks: please [open an issue](https://github.com/ItsSickRanchez/simsala/issues).

<div align="center"><br><sub>Made with ✨ and Claude · <a href="LICENSE">MIT License</a></sub></div>
