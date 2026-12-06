# Releasing PwnReader

Releases are produced by GitHub Actions when an **annotated** SemVer tag is pushed. Nothing is published by
hand, and nothing is published before the owner approves the version on a physical Kindle.

## Status vocabulary
Docs and release notes distinguish: **implemented** (code complete), **tested** (automated suite and, when
available, the KOReader emulator) and **approved on a physical Kindle** (explicit owner approval). Only the
last one allows a stable tag. No KOReader emulator is available in the current dev environment.

## Versioning
- SemVer `MAJOR.MINOR.PATCH`; pre-releases `-alpha.N`, `-beta.N`, `-rc.N` (any valid SemVer pre-release is accepted).
- Conventional Commits. Branches: `main` (integrated, release source), `feature/*`, `fix/*`, `release/*` (only if needed).
- Single source of truth: `VERSION` in `pwnreader.koplugin/pwnreader/config.lua`. `_meta.lua` carries a copy
  (KOReader reads it for the plugin list); `USER_AGENT` is derived. Never edit them by hand:
  `scripts/bump-version.sh X.Y.Z` updates both and checks consistency. It does not touch the changelog, commit or tag.
- Planned: v0.3.0 Personal Library, v0.4.0 Multi-provider, v0.5.0 Study Mode, v0.6.0 Native Updater, v1.0.0 Public Release.

## Per-version cycle
1. Consult the reference projects (see `docs/REFERENCES.md`); implement on `feature/*` / `fix/*`.
2. Run: Lua suite (`python scripts/run_tests_lupa.py` or `luajit tests/run.lua`), tooling tests
   (`python -m unittest discover -s tests/tools`), `python scripts/release_tools.py security-check`, luacheck (CI).
3. Update README, CHANGELOG (Keep a Changelog), ROADMAP; `scripts/bump-version.sh X.Y.Z`.
4. Merge to `main`; build the test package: `scripts/build-release.sh X.Y.Z` -> `dist/PwnReader-vX.Y.Z.zip` (+ `.sha256`).
5. **Owner validates on the physical Kindle and approves explicitly.** Record it in the CHANGELOG under `### Validation`
   (stable releases are refused by the workflow without it).
6. Tag the approved commit on `main`: `git tag -a vX.Y.Z -m "<what was validated>"` then `git push origin vX.Y.Z`.
7. Watch the Release workflow; confirm the release page, assets and checksum.

## What the Release workflow does (`.github/workflows/release.yml`)
1. **validate**: tag is annotated, strict SemVer, points at the triggering commit; `config.lua` == `_meta.lua` == tag;
   CHANGELOG has the entry (stable: with a `### Validation` section); stable commit is in `main`; no release/draft for
   the tag exists yet.
2. **quality**: the full CI workflow (syntax, luacheck, unit, integration, regression, tooling tests, structure,
   security checks, build). Any failure stops everything; no release is created.
3. **build**: `scripts/build-release.sh` -> `PwnReader-vX.Y.Z.zip` (only `pwnreader.koplugin/` runtime Lua files + LICENSE;
   deterministic bytes), artifact validation (integrity, safe paths, required files, forbidden files, secrets, packaged
   version), `PwnReader-vX.Y.Z.zip.sha256`, release notes from the CHANGELOG.
4. **publish** (the only job with `contents: write`): re-verify, create a **draft** release with the assets, verify uploaded
   bytes, publish, verify tag/commit/assets. Pre-releases are marked `prerelease` and never become "latest".

Actions are pinned to commit SHAs (Dependabot proposes updates). Only `GITHUB_TOKEN` is used.
The SHA-256 file detects corruption; it is **not** authentication of the publisher. Release signing is a future step.

## Rules
- Never delete, move or re-create a published tag, and never edit a published release. Fix forward with a PATCH release.
- Pre-releases also require explicit owner authorization to tag.
- If the workflow failed before publishing, fix the cause on the branch if needed and re-run the failed run for the same tag
  (Actions > Re-run) only when the tagged commit is unchanged. If the workflow reports an existing or draft release, stop and
  review it manually; the workflow never modifies existing releases.
- If the tag itself is wrong (e.g. wrong commit), do not move it: ask the owner; the usual answer is a new PATCH version.

## First release (v0.1.0): manual publication
`v0.1.0` was tagged on commit `938d4fd` before any release workflow existed, and the tag must not move. Its release was
published manually from that exact commit (see below), using the same build code in `--legacy` mode (that commit's `_meta.lua` has
no version field).

```bash
git worktree add ../pwnreader-v0.1.0 v0.1.0
python scripts/release_tools.py --root ../pwnreader-v0.1.0 build 0.1.0 --source ../pwnreader-v0.1.0 --out dist/v0.1.0 --legacy
# review notes + assets, then (owner approval):
gh release create v0.1.0 --verify-tag --title "PwnReader v0.1.0" --notes-file <notes> dist/v0.1.0/PwnReader-v0.1.0.zip dist/v0.1.0/PwnReader-v0.1.0.zip.sha256
```
Note: the tagged tree's CHANGELOG still says "pending validation"; the owner's approval is recorded in later commits. Release
notes for it must state that approval came from the owner's own Kindle test, with no device details invented.

## Install an older version / rollback / data
- Every release stays downloadable on the Releases page. To roll back: close KOReader, delete `pwnreader.koplugin`, extract the
  older ZIP's folder in its place, restart.
- Downloaded reports, library index and settings live in KOReader's data directory under `pwnreader/`, outside the plugin
  folder, so replacing/removing the plugin keeps them. To wipe them, delete that folder. Back it up by copying it.
- Before updating, you can copy the old `pwnreader.koplugin` folder aside as a backup.
- Favorites and reading history arrive in v0.3.0 and will be stored in the same data directory.
- Uninstall: delete `pwnreader.koplugin` (and optionally the data folder).

## Troubleshooting
| Symptom | Action |
|---|---|
| "not an annotated tag" | Tag was created without `-a`. Do not move a pushed tag; ask the owner (usually a new PATCH tag). |
| "does not match plugin version" | Run `scripts/bump-version.sh`, merge, then tag the new commit. |
| "no '## [X]' entry" / missing Validation | Add the CHANGELOG entry (and the recorded approval) via a new commit, then a new tag. |
| "stable tag commit is not contained in main" | Merge to `main` first. |
| "release already exists" | Never overwritten. Inspect it; fix forward with a new PATCH version. |
| Quality gate fails | Fix on a branch; the tag cannot be reused if it points at the bad commit and the owner must decide. |

## Future: native updater (v0.6.0, not implemented)
In-KOReader flow: query latest GitHub release, compare versions, show notes, download ZIP over verified TLS, verify SHA-256,
validate structure, back up the installed plugin, install after user confirmation, allow rollback, ask to restart. No silent
updates; data directory untouched. Because a checksum published beside the ZIP does not authenticate the publisher, signed
releases should be evaluated first. The release layout (`PwnReader-vX.Y.Z.zip` + `.sha256`, structure checks in
`release_tools.py`) is already designed for this.
