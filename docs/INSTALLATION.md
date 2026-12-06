# Installation

> v0.1.0 was approved on a physical Kindle; v0.2.0 awaits approval. Report your device/firmware/KOReader version when you try it.

## Requirements
- Kindle with a working jailbreak and KOReader installed (target: SpringBreak + a recent KOReader build).
- **KOReader built after 2026-10-23 is recommended** (TLS verification on by default). Older builds also work
  because PwnReader enforces verification itself, but it needs a CA bundle (see Troubleshooting).
- Wi-Fi only for browsing/downloading. Reading downloaded reports is fully offline.

## Install
1. Build or download `PwnReader-v<version>.zip` (`python scripts/package.py` creates `dist/PwnReader-v0.2.0.zip`).
2. Unzip it. You get a folder named `pwnreader.koplugin`.
3. Connect the Kindle over USB and copy that folder into KOReader's plugins directory.
   Typical location: `/mnt/us/koreader/plugins/` (KOReader folder next to `reader.lua`; some setups use
   `/mnt/us/extensions/koreader/plugins/`). **Confirm** by finding the existing `plugins/` folder that already
   contains entries like `newsdownloader.koplugin`.
4. Eject, restart KOReader.
5. Open the top menu → Tools → *More tools* → **PwnReader**.

## Update
From v0.3.0 on: **PwnReader > Settings > Software Update** (see [OTA_UPDATES.md](OTA_UPDATES.md)). Manual update, also for
versions older than 0.3.0:
Delete the old `pwnreader.koplugin` folder, copy the new one, restart KOReader. Downloaded reports are kept
(they live in KOReader's data directory under `pwnreader/`, not in the plugin folder).

## Roll back / install an older version
Every release is kept on the [Releases page](https://github.com/thebinario/PwnReader/releases). Verify with
`sha256sum -c PwnReader-vX.Y.Z.zip.sha256` (integrity only, not publisher authentication), delete `pwnreader.koplugin`,
copy the older folder, restart. Downloads and the library index are in the data directory and are kept.

## Uninstall
Delete `pwnreader.koplugin`. To also remove downloads, delete `<koreader data dir>/pwnreader/`.

## Troubleshooting
| Symptom | Likely cause / action |
|---|---|
| No PwnReader menu entry | Folder in the wrong place or not named `pwnreader.koplugin`; check `crash.log`/`koreader.log`. |
| "Secure connection failed: no CA certificate bundle found" | PwnReader refuses unverified TLS. Provide a CA bundle at `<koreader>/data/ca-bundle.crt`. Do not disable verification. |
| "HackerOne is rate limiting requests" | Wait a minute; PwnReader already backs off and honours `Retry-After`. |
| "HackerOne's response format changed" | The undocumented API changed. Open an issue with your version. |
| "Not found (the report may no longer be public)" | The author/program withdrew disclosure. |
| Wi-Fi prompt does not appear | Enable Wi-Fi manually, then retry. |
