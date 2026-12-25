# SelectTranslate — notes for Claude Code

macOS menu-bar-only app (Swift Package, SwiftUI + AppKit, macOS 13+). Selecting text in any app shows a floating button; clicking it sends the text to the Claude Messages API (streaming) to translate into Vietnamese and suggest 3 replies in the source language.

## Commands
- `make build` — compile only (`swift build`). Run this first after any change.
- `make test` — swift-testing suite for the format conversion (`Tests/`); works with Command Line Tools only.
- `make run` — build, package `~/Library/Caches/SelectTranslate/SelectTranslate.app` (outside iCloud-synced Desktop: File Provider adds FinderInfo xattrs that break codesign) (scripts/build-app.sh), ad-hoc sign, open.
- `make install` — copy to /Applications.
- `make reset-ax` — reset Accessibility permission (needed after ad-hoc rebuilds; builds signed with the self-signed "SelectTranslate Dev" keychain cert, picked up automatically by build-app.sh, keep it).

## Architecture
- `SelectTranslateApp.swift`: `MenuBarExtra(.window)` → `SettingsView`; `AppDelegate` wires `SelectionMonitor` → `PopupController`, registers `HotKey`s ⌥D (translate) and ⌥R (rewrite).
- Selection: global `NSEvent` monitors (mouse down/up, Esc). On drag > 6px or multi-click, `SelectionReader` reads `kAXSelectedTextAttribute`; if AX is unsupported it simulates ⌘C and restores the clipboard. AX only yields plain text, so on an explicit click/hotkey `readFormatted` always does ⌘C to get HTML, falling back to the AX text.
- Formatting (`Format/`): clipboard HTML (Slack's composer gives no HTML, only a Quill Delta `slack/texty` inside `org.chromium.web-custom-data` → `SlackDelta` turns it into HTML) → `HTMLToMarkdown` (libxml2) → Claude → `Markdown` → `FormattedText` (UI) or HTML + plain text (`RichText.write`, used by Copy and "Thay thế"). `RichText.isMarkdown` is false when the source has no formatting; that text stays verbatim everywhere. Suggested replies are always plain.
- UI: `FloatingPanel` = borderless `.nonactivatingPanel` at `.popUpMenu` level so the source app keeps focus. `FirstMouseHostingView` makes first click work. `PanelDragOverlay` handles moving (header) and resizing (edges, grip) of the result popup.
- Claude: `ClaudeClient.stream` parses SSE `content_block_delta`. Prompt asks for a tagged format (`<lang>`, `<translation>`, `<reply><tone><text><meaning>`) that `ResponseParser` parses incrementally while streaming.
- Rewrite mode (`TranslationSession.Mode.rewrite`): the trigger's rewrite button shows only when `SelectionReader` reports an editable AX element (never for the ⌘C fallback); ⌥R always allows it. `Prompt.rewrite` reuses the `<reply>` format → 3 English versions; "Thay thế" pastes via ⌘V into `sourceApp` and restores the clipboard.
- Two providers (`AppSettings.provider`): `.apiKey` → `ClaudeClient` (HTTP SSE); `.claudeCode` → `ClaudeCodeClient` runs `claude -p --output-format stream-json --verbose --include-partial-messages --system-prompt … --max-turns 1` in a temp dir, strips `ANTHROPIC_API_KEY` so the logged-in Pro/Max account is used, and resolves PATH via login shell (GUI apps lack terminal PATH; nvm installs need node on PATH).
- Models: settings store a `ModelFamily` (haiku/sonnet/opus), never a version. Claude Code gets the alias via `--model`; the API key path uses `ModelCatalog`, which refreshes from `/v1/models` daily.
- Settings in UserDefaults; API key in Keychain (env `ANTHROPIC_API_KEY` as fallback).
- History: `HistoryStore` (translate + rewrite results, max 20) persisted as JSON in `~/Library/Application Support/SelectTranslate/history.json`; `HistoryWindowController` shows the full list, opened from Settings "Gần đây".

## Constraints
- Swift 5 language mode (tools 5.9); classes are intentionally not `@MainActor`-annotated. Everything UI runs on main via AppKit callbacks / `DispatchQueue.main` / `Task { @MainActor in }`.
- No App Sandbox (Accessibility + CGEvent posting need it off). Distribute as signed + notarized DMG, not App Store.
- The initial scaffold was written without compiling on a Mac — if `make build` fails, fix the compile errors first.

## Ideas / TODO
- Use `kAXBoundsForRangeParameterizedAttribute` to anchor the button to the selection instead of the mouse.
- Configurable hotkey; "insert reply" into the source app; pin popup.
