# Development

Read first (every session): `CLAUDE.md`, `docs/ARCHITECTURE.md`, `docs/REFERENCES.md`, `docs/ROADMAP.md`, `CHANGELOG.md`.

## Setup
- LuaJIT (KOReader embeds LuaJIT 2.1; `goto` and the `bit` module are used).
- Optional: `luacheck` (config in `.luacheckrc`), Python 3 for `scripts/package.py` and `scripts/run_tests_lupa.py`.
- Reference clones live outside the repo (e.g. `../pwnreader-refs/`). They are never committed.

## Conventions
- English identifiers and comments; UI strings wrapped in `_()` for gettext.
- Modules are namespaced `pwnreader/...` to avoid collisions in KOReader's shared `package.path`.
- Functions return `value, err` with `err` from `core/errors.lua`; no exceptions across module boundaries.
- Pure modules (`core/http`, `domain`, `providers`, `exporters`, `services`) must not `require` KOReader modules,
  so they stay testable. Only `core/transport`, `app` and `ui/*` touch KOReader.
- Never use `loadstring`, `os.execute`, `io.popen` or `dofile` with data from the network.
- Verify every KOReader API in the KOReader source before using it; do not guess.
- Conventional Commits (`feat:`, `fix:`, `test:`, `docs:`).

## Add a provider
Subclass `providers/provider.lua`, implement only what the source supports, return it from
`getCapabilities()`, normalize into `domain/report.lua`, add fixtures from real responses, add specs.

## Release
See [RELEASING.md](RELEASING.md). Short form: `scripts/bump-version.sh X.Y.Z`, update CHANGELOG, run tests (`python scripts/run_tests_lupa.py`, `python -m unittest discover -s tests/tools`, `python scripts/release_tools.py security-check`), `scripts/build-release.sh X.Y.Z`, owner Kindle approval, then an annotated tag; CI publishes.
