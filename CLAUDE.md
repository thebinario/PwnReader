# CLAUDE.md: PwnReader project memory

**PwnReader** ("Read. Learn. Pwn.") is an open-source, native KOReader plugin (Lua/LuaJIT) to discover, download
and read public vulnerability reports offline on a jailbroken Kindle. First provider: HackerOne.
Code and comments in English; UI English (gettext-ready, pt_BR planned).

## Start of every session, read in this order
`CLAUDE.md`, `docs/ARCHITECTURE.md`, `docs/REFERENCES.md`, `docs/ROADMAP.md`, `CHANGELOG.md`.
Before any new feature, check whether a reference project (QuickRSS, KOReader, NewsDownloader, h1grep) solved it.

## Hard constraints
- All processing on-device, Lua only. No FastAPI/Node/Python runtime, VPS, Docker, own backend or server.
- Real data in production UI; mocks/fixtures only under `tests/`.
- Native KOReader widgets; low memory/battery; respect rate limits; public reports only; no auth bypass.
- Never disable TLS verification. Never `loadstring`/`os.execute` on report content.
- Do not modify KOReader internals. Do not invent KOReader APIs: confirm in source first.
- Never claim it works on the Kindle without a real device test.
- Conventional Commits. No secrets in Git.

## Reference projects
QuickRSS (architecture/UI), KOReader + NewsDownloader (APIs, EPUB), h1grep (HackerOne GraphQL), hackerone-reports
and HackerOne-Disclosed-Reports (taxonomy), awesome-koreader (discovery). Details/commits: `docs/REFERENCES.md`.
Local clones: `D:/workspace/pwnreader-refs/` (outside the repo).

## Architecture (see docs/ARCHITECTURE.md)
`ui -> services -> providers -> core/http -> injected transport`; `domain` (incl. `query`, `taxonomy`) + `exporters` pure.
All search filters/sorting are evaluated by HackerOne via Lucene `query_string` built only by `domain/query.lua`.
Namespaced `pwnreader/...` modules. Errors are `value, err` with `core/errors`.

## Versioning, branches and releases (permanent policy; details in docs/RELEASING.md)
- SemVer + Conventional Commits. Branches: `main`, `feature/*`, `fix/*`, `release/*`. No force push, no history rewriting.
- Version single source: `VERSION` in `pwnreader/config.lua` (`_meta.lua` mirrors it); change only via `scripts/bump-version.sh`.
- Official releases = annotated tags pushed by the owner's go-ahead; CI (`release.yml`) publishes. NEVER create/push a tag,
  and never publish a release, without explicit owner approval after a physical-Kindle test. Pre-releases need it too.
- NEVER delete, move or modify a published tag or release; fix forward with a PATCH. A partial release stops the workflow.
- Cycle: reference check -> implement -> tests -> security review -> docs/CHANGELOG/ROADMAP -> bump -> test ZIP -> owner Kindle
  validation -> tag -> CI publishes -> verify -> next version.
- Docs must separate "implemented", "tested (emulator/automated)" and "approved on physical Kindle".
- Workflows: actions pinned by SHA, least-privilege permissions, only `GITHUB_TOKEN`, no HackerOne credentials in CI;
  live-API checks (`scripts/live_contract_check.py`) are manual and opt-in.
- Planned: v0.3.0 Personal Library, v0.4.0 Multi-provider, v0.5.0 Study Mode, v0.6.0 Native Updater, v1.0.0.

## Native updater policy (v0.3.0+; docs/OTA_UPDATES.md)
- The updater is part of the product: **every future version must stay compatible with it** (asset names, STORE ZIP,
  `release-manifest.json` schema 1, `DATA_SCHEMA` rules). Contract changes need a manifest `schema` bump + migration path.
- Never weaken: fixed repository, exact host allowlist, asset-name+URL selection, SHA-256 checks, archive limits and
  name rules, no code from packages is ever loaded/run, confirmation before install, backup before swap, no silent installs.
- The checksum is integrity only, not authentication; signing is planned (v0.6.0). Do not claim otherwise.
- Personal data stays in the data directory, never inside the plugin folder.

## Testing
`luajit tests/run.lua`, `python -m unittest discover -s tests/tools` (release tooling), or `python scripts/run_tests_lupa.py` (venv with `lupa`). Always report which tests ran.
Manual Kindle checklist in `docs/TESTING.md`. Review procedure: run tests, mutation-check security tests,
re-verify any KOReader API used against the source, update docs/CHANGELOG.

## State (2026-12-06)
v0.1.0 and v0.2.0: approved by the owner on a physical Kindle (tags `v0.1.0`, `v0.2.0`, published releases).
v0.3.0 (Personal Library + Native Updater): approved by the owner on a physical Kindle (manual install); tag `v0.3.0`.
OTA update v0.3.0 -> pre-release `v0.3.1-rc.1` was done on the Kindle and approved by the owner (USB not needed);
"Restore previous version" has not been reported as tested.
v0.3.1-rc.3 (Minimalist Security Library UI) was installed by OTA and approved by the owner on a physical Kindle.
Official `v0.3.1` (same code, release/0.3.1) is prepared; its tag needs the owner's explicit go-ahead.

## Work in progress (branches, not released)
`feature/smart-code-reader` (Smart Code Reader; docs/SMART_CODE_READER.md; draft PR #1) and `feature/multi-provider`
(sources UI; draft PR #2). Both run in the KOReader emulator (WSL2, `scripts/run-emulator.sh`; screenshots in
`docs/screenshots/`) and are NOT tested on a Kindle. Smart Code Reader pre-releases: `v0.3.2-rc.1` (published
pre-release, installed on the Kindle by OTA) and `v0.3.2-rc.2` (`release/0.3.2-rc.2`: notes before payloads, git diffs,
file:line:col listings; tag created only with the owner's go-ahead, not yet tested on the Kindle). State of every branch: `docs/BRANCH_STRATEGY.md`.
Design rules: `docs/DESIGN_SYSTEM.md`. Never use `Blitbuffer.gray()` (inverted scale).

## Next steps
1. Owner confirms the official `v0.3.1` tag; then v0.4.0 Multi-provider, v0.5.0 Study Mode, v0.6.0 Release signing, v1.0.0.
3. Later: storage quotas, annotation integration, images in EPUB.

## UI design policy (v0.3.1+)
Approved mockups (600 x 800, Kindle 10th gen reference) live in `docs/design/*.svg`. Screens are pure layout modules
(`ui/layout.lua`, `ui/screens/*`) painted by `ui/canvas.lua`; `tests/unit/layout_spec.lua` compares every element with
the mockups, so a layout change must update the mockup and the test together. The old Menu-based screens stay reachable.

## Decisions
See table in `docs/ARCHITECTURE.md` (own TLS verification, own ZIP writer, escape-all-HTML, no auth).
License: MIT (chosen by the assistant as a default; owner may change).

## Known problems
- Hostname verification relies on LuaSec cert API not exercised on a device.
- Requests are not cancellable. Images/attachments/comments not available.
- HackerOne public search serves max 50 results per query (we honour `hasNextPage`); counts cap at 10,000.
- Taxonomy is static (verified 2026-12-06) and can go stale; no emulator was available to run KOReader UI.
- HackerOne endpoints are undocumented and may change or add bot protection.
- CI (feature/cicd run 47664348662): luacheck, Linux LuaJIT suite and build passed on GitHub. StyLua is advisory
  (code predates it). `release.yml` has NOT run yet: it is only exercised by a real tag push (needs owner approval).
