# Smart Code Reader

Status (branch `feature/smart-code-reader`, not released):
- **Implemented**, covered by 278 automated Lua tests.
- **Run inside the real KOReader emulator** (KOReader 2026.07.1 for Linux, 600x800, WSL2), against real HackerOne
  reports: Code Viewer, wrapping, formatted JSON, HTTP/JavaScript/Python blocks, export, the rendered EPUB and its CSS
  (screenshots in `docs/screenshots/smart-code-reader/`). Findings from the real engine fixed three bugs (hyphenated
  code in the EPUB, an orphaned language label, viewer columns mis-measured).
- **NOT tested on a physical Kindle.**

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
| Code Viewer | `ui/code_viewer.lua` | KOReader's native `TextViewer` (`text_type = "code"`: monospace face; font size and search are in the viewer's own menu). Prev / Next block, Original / Formatted, Export original. Wrapping width is measured from the real monospace face. Optional bold/italic emphasis through TextViewer's HTML mode (off by default, see below). |
| Indented Markdown blocks | `domain/code_blocks.lua` `indentedAt` | 4-space/tab blocks are detected only after a blank line and never inside paragraphs, lists or nested lists; the renderer and the extractor share the same function, so the EPUB and the Code Viewer agree. |
| XML/HTML view | `domain/code_format.lua` `xml` | Display-only re-indent of balanced markup; only whitespace between tags changes. Gives up (shows the original) on unbalanced, raw-text (`script`, `style`, `pre`), huge or deep input. |
| Git diffs | `language_detector.lua`, `code_format.lua` (`diff` render option), `syntax_highlight.lua` | `diff`/`patch` is a language. Declared in the source, or detected from `diff --git`, a `@@ -a,b +c,d @@` hunk header, a `---`/`+++` file pair, or a **bare sequence of removed and added lines** (`- old` / `+ new`, with or without a space after the sign): that sequence is a commit's change. The bare form needs BOTH a `-` and a `+` line and the signed lines must be >= 60% of the non-blank lines, so a list of `-` items, shell xtrace (`+ cmd`), `-rw-r--r--` listings and option lists stay as they were. A language declared by the source (for example ```` ```php ````) still wins over the heuristic. The `+`/`-` sign stays in column 0; a wrapped added/removed line keeps its sign before the continuation mark (`+» `, `-» `), so a removal can never be read as an addition. With emphasis on: added lines and headers bold, removed lines grey italic. Text is never changed. |
| Notes before the payload | `language_detector.lua` `splitPreamble`, `code_format.lua` `withPreamble` | Leading blank lines, comments (`#`, `//`, `--`, `/* */`, `<!-- -->`), bold labels, `Note: ...` and short lines ending in `:` ("Response:", "Request sent by the exploit:") are recognised as notes. The payload after them decides the language (JSON, HTTP, XML/HTML only) and is the only part that is re-indented; the notes stay byte for byte. Code that merely starts with a comment (Python, JavaScript, shebang scripts, prompts) is unaffected; at most 30 note lines. |
| file:line[:col] listings | `domain/code_format.lua` `listing` | `grep -n`/ripgrep/compiler-style blocks: `path/file.php:41   code`, `path/file.php:41:    code` (grep -n), `src/app.js:12:5: message` (line and column) and bare references with no code at all (`lib/A.php:41`). The location becomes a right-aligned `LINE` / `LINE:COL` column, the file name a header when it changes, and the whitespace the prefix added is removed so the real indentation shows. A bare reference only counts for a source-code extension (`example.com:8080` is not one) and a number glued to code (`a.php:41foo`) is not a reference. Needs >= 3 matching lines and >= 70% of the non-empty lines; display only (Original shows the saved text). The EPUB keeps the original text unchanged. |
| Old downloads | `services/code_block_service.lua` `recoverFromEpub` | Blocks are recovered from the report's own EPUB (`<pre class="code">` / `<pre><code>`, entities un-escaped, strict ZIP limits), marked "recovered", and saved once. Nothing is re-downloaded or removed. |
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
- **Monochrome emphasis is opt-in** (Settings > Emphasise keywords and comments). It uses `TextViewer`'s HTML mode
  (`text_format = "html"`, verified in the KOReader source): keywords/keys bold, comments grey italic, line numbers
  grey, line-based tokenisers for Python, JS/TS, PHP, Go, Java, C/C++, Bash, PowerShell, SQL, YAML, JSON, HTTP and XML/HTML
  (block comments and multi-line strings are not emphasised). Emulator finding: that mode renders with MuPDF's thin
  Courier, clearly less legible than the plain view on a 6" screen, so it is OFF by default; it falls back to the plain
  view if the HTML widget cannot be created. The emphasis only labels text, never changes it (tests join the segments
  and compare with the line for every language and hostile inputs). Tokeniser ideas follow Prism/highlight.js token
  classes; no code from them was copied (not read line by line; see REFERENCES).
- **Landscape, horizontal scrolling and a code font choice are still not implemented.** `TextViewer` soft-wraps, so
  horizontal scrolling would need a custom widget (a scroll-pane over a `TextWidget` per line plus gestures), which is
  a larger piece of UI that I did not write without a device to test gestures on. Rotation belongs to KOReader's own
  screen-rotation setting. The monospace face and size are TextViewer's own (size in its menu).
- **Old downloads:** recovery from the EPUB works for every block the EPUB renders as `<pre>`. It cannot recover the
  exact bytes when the old Markdown renderer treated a block differently (for example blocks inside lists), and the
  original line breaks inside `<pre>` are those the engine saved; the view says "recovered". Verified in the
  emulator: with the saved originals deleted, the previously downloaded report showed "Code blocks (10)", the viewer
  said "recovered", and the originals were saved again (screenshot 13).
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
