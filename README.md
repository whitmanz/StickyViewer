# StickyViewer

A transparent, always-on-top floating window for interview prep. Write questions and answers in Word, import them, edit them in place, and keep the window floating above your video call.

## Features

- Transparent, chrome-free, always-on-top window (`Cmd+Q` to quit).
- **Import Word** — pick a `.docx` and questions/answers are parsed and numbered automatically.
- **In-app editing** — click `Edit` to change any question or answer, add answer paragraphs, insert or delete questions.
- **Save** (`Cmd+S`) writes changes back to the HTML file and creates a timestamped backup first.
- **New interview** resets to a blank template with one sample Q&A.
- Standard text editing inside the window: `Cmd+C/V/X/A/Z` (copy, paste, cut, select all, undo) and the right-click menu work in editable fields.
- Everything is local. No account, no upload, no network requests.

## Requirements

- macOS
- Swift 5.5+ (`xcode-select --install` is enough; no full Xcode needed)

## Build & Run

```bash
swiftc -O main.swift DocxParser.swift -o StickyViewer

# Use Interview_Prep.html from the app bundle, then the current directory:
./StickyViewer

# Or point it at any HTML file:
./StickyViewer /path/to/Interview_Prep.html
```

To build a `.app` bundle, put `Interview_Prep.html` in `Contents/Resources/` so the default path resolves via `Bundle.main`.

## Word format

Use the built-in heading styles:

| Word style | Becomes |
|---|---|
| Heading 1 | Theme (section) |
| Heading 2 | Question |
| Normal / body text | Answer paragraph |

All body paragraphs under a question are grouped as that question's answer. Any hand-written numbers (`1.`, `Q1.`, etc.) are stripped and questions are renumbered on import. Images and rich-text formatting are ignored.

## Files

| File | Purpose |
|---|---|
| `main.swift` | App, transparent window, JS bridge, save + backup |
| `DocxParser.swift` | `.docx` (zip + XML) parser |
| `Interview_Prep.html` | Blank editable template with one sample Q&A |

## License

MIT — see [LICENSE](LICENSE).
