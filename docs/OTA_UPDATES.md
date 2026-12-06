# Native updates (OTA)

PwnReader can update itself on the Kindle: **PwnReader > Settings > Software Update**. No computer, cable or
server of ours is involved. Status: implemented and covered by automated tests; the manual install of v0.3.0 was approved on a Kindle, and an
OTA update (v0.3.0 -> v0.3.1-rc.1: check, download, verify, install, restart) was approved by the owner on a Kindle.
**Rollback via the UI has not been reported as tested on a device yet.** (see the checklist in [TESTING.md](TESTING.md)). Updates are never installed without confirmation.

## What the user sees
- Installed version, latest version, last check, status, download size, release notes.
- **Check for updates**, **Download update** (download + verification only), **Install update** (asks first),
  **Restore previous version**.
- Settings (all in the same menu): *Check for updates on startup* (off), *Include pre-releases* (off),
  *Keep previous version backup* (on). Automatic install does not exist.
- The optional startup check runs at most once per 24 hours, only when Wi-Fi is already connected (it never turns
  Wi-Fi on), and only shows a notification.

## Distribution contract (shared with CI)
Each GitHub Release published by `.github/workflows/release.yml` carries exactly:

| Asset | Purpose |
|---|---|
| `PwnReader-vX.Y.Z.zip` | `pwnreader.koplugin/` runtime Lua files + `LICENSE`, **STORE (uncompressed)** |
| `PwnReader-vX.Y.Z.zip.sha256` | `<sha256>  <zip name>` |
| `release-manifest.json` | `{schema, plugin, version, zip, sha256, size, data_schema}` |

`scripts/release_tools.py validate-release` checks that the three agree before anything is published, and the
updater re-checks on the device. A release missing any asset is shown as "cannot be installed in-app". The
manifest has no minimum-KOReader field because none is known; it can be added later (unknown fields are ignored).

## Flow (all steps in `pwnreader/services/`)
1. `GET https://api.github.com/repos/thebinario/PwnReader/releases/latest` (or `/releases?per_page=20` when
   pre-releases are enabled: highest SemVer wins). Unauthenticated; no token exists anywhere in the plugin.
2. Compare with the installed version using SemVer rules (`core/semver.lua`): `0.9.0 < 0.10.0`,
   `0.4.0-beta.1 < 0.4.0`. A lower or equal version is never offered (no downgrades).
3. Select assets by exact name **and** exact URL `https://github.com/<repo>/releases/download/<tag>/<name>`.
   "Source code" archives, branches and drafts are never used.
4. Download the manifest, checksum and ZIP (HTTPS only, exact host allowlist: `api.github.com`, `github.com`,
   `objects.githubusercontent.com`, `release-assets.githubusercontent.com`; redirects re-validated; size caps;
   timeouts; retries/backoff; HTTP 403/404/429 mapped to readable errors).
5. Verify: manifest fields match the release; checksum file == manifest; GitHub's `digest` (when present) ==
   checksum; size equals the manifest; SHA-256 of the bytes equals the checksum (`core/sha256.lua`, tested against
   NIST vectors). Any disagreement aborts.
6. Inspect the archive before extracting (`core/archive.lua`): STORE only, CRC-32 per file, safe relative names
   (no `..`, absolute, backslash, hidden, odd characters), no symlinks/special files, no duplicates (case-insensitive),
   limits (4 MB zip, 1 MB/file, 5 MB total, 200 entries), only `*.lua` and `LICENSE` under `pwnreader.koplugin/`,
   required files present, no development paths. `config.lua`/`_meta.lua` are read as **text with patterns** to confirm
   the version and data schema match the release; nothing from the package is ever loaded or executed.
7. Extract into staging `<data>/pwnreader/update/staging/` (never inside a plugins folder).
8. On *Install* (after confirmation): free-space check, **backup** of the running plugin to
   `<data>/pwnreader/backup/<version>/`, full copy of the new version to `plugins/pwnreader.koplugin.new`
   (the plugin loader ignores folders not ending in `.koplugin`), then two renames in the same directory:
   `pwnreader.koplugin -> pwnreader.koplugin.old`, `.new -> pwnreader.koplugin`. If the second rename fails the first is
   undone. Old and new files are never mixed (the whole folder is swapped).
9. State is written to `update_state.json`. The UI then asks to restart KOReader (`UIManager:restartKOReader()`
   where `Device:canRestart()`); until restart all PwnReader actions ask for it, so old and new modules cannot mix.
10. **Confirmation:** on the first start of the new version, `Installer:recover()` marks the update confirmed,
    deletes `.old`/staging, and keeps the previous version's backup (the two newest backups are kept; none if the user
    disabled "Keep previous version backup").

## Data preservation
Personal data never lives in the plugin folder: `index.json` (downloads), `*.epub`, `personal.json` (favorites,
history, read dates), `update_settings.json`, `update_state.json`, `schema.json` are all under
`<KOReader data dir>/pwnreader/`. Only the plugin folder is replaced. Reading progress/annotations/highlights are
stored by KOReader next to each EPUB (`.sdr`), also untouched. A test installs and rolls back between two versions
and compares every personal file byte for byte. `schema.json` versions the on-disk layout (`Config.DATA_SCHEMA`);
before any migration the data files are copied aside, a newer schema than the code understands is refused, and an
update or rollback that would lower the data schema is refused.

## Rollback
*Restore previous version* installs the newest other backup with the same swap procedure; the version being replaced
is backed up first so you can go forward again. A backup missing required files, or recorded with a newer data
schema, is never offered/used.

## Security model and limits
- The updater replaces the plugin's own code, so everything is treated as hostile input (see steps 3-6).
- **The SHA-256 file only proves the download was not corrupted. It does not prove who published it**: whoever can
  edit the release can edit the checksum and manifest too. The trust anchor is HTTPS to GitHub plus control of the
  repository. Release **signing** (e.g. a public key shipped in the plugin) is the planned hardening; the
  manifest/checksum layout leaves room for a signature asset.
- TLS is verified by PwnReader itself (`core/transport.lua`, fails closed without a CA bundle).
- Requests are not cancellable; they have timeouts.
- The swap is two `rename` calls. A power loss exactly between them leaves `pwnreader.koplugin.old` and no
  `pwnreader.koplugin` (the plugin would not load at all). See manual recovery.
- If the *new* version has a bug that stops it from loading, the in-app rollback is unavailable (the plugin does not
  run). Use manual recovery.
- `lfs.symlinkattributes` could not be confirmed in KOReader's source; the device filesystem helper uses it only if
  present, otherwise `lfs.attributes`. Extracted packages never contain links either way.

## Manual recovery (plugin no longer loads or rollback is unavailable)
Connect via USB (or any file access), then in KOReader's `plugins/` folder (typically `/mnt/us/koreader/plugins/`;
confirm on your device):
1. If `pwnreader.koplugin` is missing but `pwnreader.koplugin.old` exists: rename `.old` to `pwnreader.koplugin`.
2. Otherwise delete `pwnreader.koplugin` and copy
   `<KOReader data dir>/pwnreader/backup/<version>/pwnreader.koplugin` into `plugins/`
   (data dir is usually `/mnt/us/koreader/`), or extract any older release ZIP from the GitHub Releases page.
3. Delete leftovers `pwnreader.koplugin.new` / `pwnreader.koplugin.old` if present and restart KOReader.
Downloads, favorites and history are not affected by any of this.

## Future
Signed releases; optional minimum-KOReader field in the manifest; resumable downloads; cancellable requests.
All future versions must keep honouring this contract (asset names, manifest schema 1, STORE ZIPs) or bump
`schema` with a migration path, so older installed versions can still update.
