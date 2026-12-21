<p align="center">
  <img src="docs/icon.png" width="128" alt="Vigil app icon">
</p>

<h1 align="center">Vigil</h1>

<p align="center">
  <b>The AI assistant that lives in your Mac's menu bar.</b><br>
  Select text anywhere, press <kbd>⌥</kbd> <kbd>Space</kbd>, and ask.
</p>

<p align="center">
  <a href="https://github.com/Dawn4-debug/Vigil/releases/download/v1.0.0/Vigil-1.0.0.dmg"><b>⬇ Download for Mac</b></a>
  &nbsp;·&nbsp;
  <a href="https://vigil.get-mac.workers.dev">Website</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/Dawn4-debug/Vigil/issues">Report an issue</a>
</p>

<p align="center">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue">
  <img alt="Platform: macOS" src="https://img.shields.io/badge/platform-macOS-lightgrey">
  <img alt="Built with SwiftUI" src="https://img.shields.io/badge/built%20with-SwiftUI-orange">
</p>

<p align="center">
  <img src="docs/screenshot-1-select-and-ask.png" alt="Select text in any app, press Option+Space, and Vigil opens with your selection ready">
</p>

Vigil is a fast, native macOS menu bar app for chatting with AI. Highlight text in any app, press a shortcut, and ask. Your recent chats are always one click away, and you can switch between Groq, OpenAI, Anthropic or local Ollama models whenever you like.

There is no account and no server of mine. You bring your own API key, or run fully local with Ollama.

## Features

- **Summon it anywhere.** A global shortcut (<kbd>⌥</kbd> <kbd>Space</kbd> by default, changeable in Settings) opens Vigil above whatever you're doing.
- **Reads your selection.** Selected text is captured before Vigil takes focus. If an app doesn't expose its selection, Vigil falls back to the clipboard.
- **Slash commands.** `/explain`, `/fix`, `/summarize`, `/rewrite`, `/translate`, `/code`.
- **Your models, your choice.** Groq, OpenAI, Anthropic and Ollama. Each conversation remembers its own model.
- **Recent chats, always there.** Search and reopen past conversations right from the popover.
- **Streams in the background.** Switch threads while a reply is still arriving.
- **Images and files.** Paste screenshots, drag and drop, or attach files and scanned PDFs (with on-device OCR).
- **Keeps every answer.** Regenerate as often as you like and flip between versions.
- **Edit and resend.** Fix an earlier message and run it again. Undo restores replies it removed.
- **Honest about context.** When a long chat outgrows the model's window, Vigil shows where older messages stopped being sent.
- **Dictate and listen.** Speak your prompt, and have answers read aloud.
- **Personas.** Standard, Coder, Editor, Translator, Concise, or your own instructions.
- **Looks the part.** Four dark themes, four accents, four interface typefaces, and syntax-highlighted code blocks with one-click copy.
- **Temporary chat.** <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>T</kbd> opens a conversation that never enters your history.
- **Export and backup.** Copy a thread as Markdown, or back up and restore everything as JSON.

<p align="center">
  <img src="docs/screenshot-2-recent-chats.png" width="49%" alt="Recent chats in the Vigil popover">
  <img src="docs/screenshot-3-switch-models.png" width="49%" alt="Switching between Groq, OpenAI, Anthropic and Ollama">
</p>

## Install

1. Download [`Vigil-1.0.0.dmg`](https://github.com/Dawn4-debug/Vigil/releases/download/v1.0.0/Vigil-1.0.0.dmg) from the [Releases](https://github.com/Dawn4-debug/Vigil/releases) page.
2. Open the disk image and drag **Vigil** to your **Applications** folder.
3. Launch Vigil. It appears as an eye icon in your menu bar.

**Requires macOS 13 or later.**

### First launch: unsigned build

Vigil v1.0.0 is not signed with an Apple Developer ID, so macOS may block it the first time you open it. Either run this once in Terminal:

```bash
xattr -cr /Applications/Vigil.app
```

or try to open Vigil, then go to **System Settings → Privacy & Security**, scroll to the Security section and click **Open Anyway**.

## Set up a model

Open **Settings**, pick a provider and paste your key, then click **Test connection**.

| Provider | Key |
| --- | --- |
| Groq (has a free tier) | [console.groq.com/keys](https://console.groq.com/keys) |
| OpenAI | [platform.openai.com/api-keys](https://platform.openai.com/api-keys) |
| Anthropic | [console.anthropic.com/settings/keys](https://console.anthropic.com/settings/keys) |
| Ollama | No key. Install [Ollama](https://ollama.com), pull a model, and it runs locally. |

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Open Vigil anywhere | <kbd>⌥</kbd> <kbd>Space</kbd> (customizable) |
| New conversation | <kbd>⌘</kbd> <kbd>N</kbd> |
| Temporary chat | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>T</kbd> |
| Open full window | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>W</kbd> |
| Copy thread as Markdown | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> |
| Settings | <kbd>⌘</kbd> <kbd>,</kbd> |
| Paste screenshot or file | <kbd>⌘</kbd> <kbd>V</kbd> |
| Previous prompts | <kbd>↑</kbd> / <kbd>↓</kbd> in the composer |

Click the menu bar icon to toggle the popover. Right-click it for New Conversation, Settings and Launch at Login.

## Privacy

- API keys are stored in the **macOS Keychain**, never in a file.
- Conversations are saved as local JSON in your Application Support folder.
- Only what you send goes to the provider you chose. With Ollama, nothing leaves your Mac.
- Vigil asks for Accessibility access only to read your selected text, and Speech and Microphone access only if you dictate. Each is optional.

## Build from source

> Needs Xcode on macOS. <!-- TODO: confirm the minimum Xcode version, project filename and any package dependencies -->

```bash
git clone https://github.com/Dawn4-debug/Vigil.git
cd Vigil
open Vigil.xcodeproj   # then press ⌘R
```

## Contributing

Bug reports, ideas and pull requests are welcome. Please [open an issue](https://github.com/Dawn4-debug/Vigil/issues) first for anything big, so we can talk it through.

## License

[MIT](LICENSE)
