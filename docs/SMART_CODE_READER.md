# Smart Code Reader

Status: **implemented and covered by automated tests** (branch `feature/smart-code-reader`, not released).
**Not run inside KOReader, no emulator and no real screenshots yet, and not approved on a physical Kindle.**

Bug-bounty reports are full of PoC code, HTTP requests, JSON responses and shell commands. The Smart Code Reader
finds those blocks, names their language, and shows them in a way that fits a 6" screen, **without ever changing
the original text**. All of it is local Lua: no AI, no network, no extra runtime.

## What it does
| Piece | Where | Notes |
|---|---|---|
| Fenced code block extraction (``` and ~~~, info string, longer fences, unterminated) | `domain/code_blocks.lua` | Keeps the exact bytes between the fences. Limits: 200 blocks, 256 KB per block, 1 MB per report. |
| Language detection | `domain/language_detector.lua` | The language declared by the source wins. Heuristics only when it is missing or unknown; if nothing scores clearly the block is **Plain text**. |
| Display formatting | `domain/code_format.lua` | JSON re-indent (no re-ordering, only whitespace outside strings changes), HTTP body re-indent, line numbers, visual wrapping, terminal-control stripping. View only. |
| Backend / storage / export | `services/code_block_service.lua` | Originals are kept next to the EPUB as `<id>.code.json`; export writes `code-<id>-<n>.<ext>` in the data folder. |
| EPUB | `exporters/markdown.lua`, `epub.lua` | With *Smart code formatting* on, each block gets a `PYTHON · 4 lines` label and a `<pre class="code lang-python">`. The code inside is the original, escaped. |
| Code Viewer | `ui/code_viewer.lua` | KOReader's native `TextViewer` (`text_type = "code"`: monospace face; font size and search are in the viewer's own menu). Prev / Next block, Original / Formatted, Export original. |
| Entry point | report details -> **Code blocks (n)** | Works for downloaded reports offline (from the saved originals) and for reports opened from a list. |
| Settings | PwnReader > Settings > **Code & Technical Content** | Smart code formatting (new downloads), line numbers, wrap long lines, format JSON, format HTTP bodies. Stored in `preferences.json`. |

Detected languages: Python, JavaScript, TypeScript, PHP, Go, Java, C, C++, Bash, PowerShell, SQL, HTTP, JSON, XML,
HTML, YAML, terminal sessions (`$ ` prompt) and plain text.

## The preservation rule
- The stored block text is the byte sequence found between the fences: tabs, spaces, quotes, escapes, payloads, `\r`.
- Formatting happens only when building the **view**: tabs are shown as 4 spaces, JSON/HTTP-body whitespace is
  re-indented, long lines are wrapped, control characters are shown as `?`. The title says **formatted view**
  whenever the view differs from the original, and **Original** shows it untouched (still tab-expanded and
  control-safe so it is displayable).
- A wrapped continuation row starts with `» ` and has **no line number**. Line numbers always count original lines.
- Invalid JSON, oversized or too deep JSON, and non-HTTP text are shown as they are.
- Nothing from a report is ever executed, `load`ed or passed to a shell. Export only writes the original text to a
  name built from a validated report id, a validated block number and a fixed extension.

## Limits and honest notes
- **EPUB engine support is not confirmed on a device.** The CSS reuses `white-space: pre-wrap` and `monospace`, which
  the approved v0.1.0 EPUBs already used; the new `border-left` / `font-weight` on the label and block are untested
  in KOReader's reader engine (crengine source is not part of the reference clones).
- **No line numbers inside the EPUB** (would pollute copy/select and rely on CSS counters the engine may not have).
  Line numbers exist in the Code Viewer.
- **Indented (4-space) Markdown code blocks are not detected**: the existing Markdown renderer does not produce code
  from them either, and guessing risks turning list continuations into code.
- **No syntax highlighting.** The Code Viewer is plain text; highlighting by colour is out of scope for E-Ink and
  weight/shade styling is not available in `TextViewer`. The "monochrome highlighting" setting was therefore **not** added.
- **No landscape mode, no horizontal scrolling, no code font family choice**: `TextViewer` soft-wraps and offers only
  its own text settings; PwnReader does not invent APIs. Our own wrapping uses a fixed 36-column width and can
  double-wrap when the chosen font is wider.
- **XML/HTML pretty-printing is not implemented** (the original is shown).
- Reports already downloaded before this feature have no saved originals; use **Remove download** and download again
  to get the Code Viewer offline for them. Their EPUBs are unchanged.
- Re-generating an EPUB (download again) after changing the *Smart code formatting* switch replaces the file; KOReader keeps
  highlights and position in the `.sdr` folder by file path, so they normally survive, but this has not been tested.

## Tests (automated)
`tests/unit/smart_code_spec.lua`, `tests/integration/code_reader_spec.lua`: language aliases and detection, prose never
classified as code, hostile/oversized input, extraction (info strings, long fences, unterminated, CRLF, limits),
byte-for-byte preservation (tabs, Unicode, URL-encoded payloads), JSON re-indent without reordering, invalid JSON
untouched, HTTP view, ANSI stripping, numbering and marked wrapping on UTF-8 boundaries, EPUB escaping,
offline originals, export path safety, corrupt sidecar, preferences. Mutation checks: trimming/expanding the original,
keeping ANSI sequences, a loose detector and a dropped HTTP-method allowlist each make a test fail.

## Manual checklist (Kindle)
1. Download a report with several code blocks; open it in the reader: labels such as `PYTHON · 4 lines` appear and the code is monospace.
2. Report details -> **Code blocks (n)**: block 1 opens; Prev/Next move between blocks; the title shows `language · i/n · lines`.
3. Press **Original**, then **Formatted**; the original must match the report exactly (indentation, payload).
4. Long lines wrap with `» ` and numbers stay on real lines only.
5. **Export original**: the file appears in the PwnReader data folder with the original text.
6. Turn the switches in Settings > Code & Technical Content off/on and confirm the view changes accordingly.
7. Switch Wi-Fi off and repeat 2-5 for a downloaded report.
