# PwnReader

[![CI](https://github.com/thebinario/PwnReader/actions/workflows/ci.yml/badge.svg)](https://github.com/thebinario/PwnReader/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/thebinario/PwnReader)](https://github.com/thebinario/PwnReader/releases/latest)
[![License: MIT](https://img.shields.io/github/license/thebinario/PwnReader)](LICENSE)
[![Downloads](https://img.shields.io/github/downloads/thebinario/PwnReader/total)](https://github.com/thebinario/PwnReader/releases)

Downloads: [Releases](https://github.com/thebinario/PwnReader/releases). Release process: [docs/RELEASING.md](docs/RELEASING.md).

**Read. Learn. Pwn.**

A native [KOReader](https://github.com/koreader/koreader) plugin that lets you browse, download and read public
HackerOne vulnerability disclosures offline on an e-ink Kindle. Everything runs on the device, in Lua. There is
no backend, server or companion app.

> **Status:** v0.1.0 and v0.2.0 (Report Explorer) were both tested and approved on a physical Kindle by the owner.
> **v0.3.0 (Personal Library + Native Updater) was also approved on a Kindle (manual install).** Update from the device: Settings > Software Update ([docs/OTA_UPDATES.md](docs/OTA_UPDATES.md)).
> The on-device checklist is in [docs/TESTING.md](docs/TESTING.md).

> **Pre-release v0.3.1-rc.2 (new "Minimalist Security Library" interface) is implemented and passes the automated tests,
> but has not been run on a Kindle yet.** It is a pre-release: the stable release stays v0.3.0 until the owner approves it.

## What works

- **Latest Reports**: newest public HackerOne disclosures (all publicly disclosed reports), 25 at a time.
- **Search Reports**: keyword search across the whole public base.
- **Filters** (tap the first row of any list): severity, vulnerability category, weakness (CWE), program,
  reward range, year disclosed, and sort by newest / oldest / highest bounty. Filters combine (AND between
  filters, OR inside one). They run on HackerOne's side, so counts and order describe the whole base.
- **Vulnerability Types**, **Top Bounties**, **Reports by Program** shortcuts.
- **Report details**, **Download** as EPUB, **Open** in KOReader's reader, **Remove**; **Downloaded Reports**
  works fully offline.

- **Minimalist Security Library UI** (v0.3.1-rc.2, pre-release): Discover, Library, Updates and Settings tabs with fixed
  bottom navigation, opened from PwnReader > Open PwnReader. Mockups: [docs/design](docs/design).
- **Favorites**, **Reading History** (open counts, "mark as read" date), **Settings > Software Update** (v0.3.0).

Not implemented yet: storage quotas, annotation integration, detailed reading statistics. See [docs/ROADMAP.md](docs/ROADMAP.md).

**Smart Code Reader (in development, branch `feature/smart-code-reader`):** code blocks in reports are labelled by language and
open in a dedicated Code Viewer with numbered lines and JSON/HTTP formatting, while the original text is always preserved.
Tested automatically and in the KOReader emulator, not yet on a Kindle; see [docs/SMART_CODE_READER.md](docs/SMART_CODE_READER.md).

## Install

Copy `pwnreader.koplugin/` into KOReader's `plugins/` directory and restart KOReader. Details and
troubleshooting: [docs/INSTALLATION.md](docs/INSTALLATION.md).

Menu location: top menu → Tools (gear/wrench tab) → *More tools* → **PwnReader**.

## Limits you should know about

- **HackerOne's public search returns at most 50 results per search** (and counts saturate at 10,000).
  PwnReader tells you when that happens; narrow the search (year, program, severity, keywords) to reach the rest.
- HackerOne exposes weakness names, not numeric CWE ids, so the CWE filter matches by name.

- Only **public, disclosed** reports are accessible. Nothing requires or uses a HackerOne account.
- Report images and attachments are **not** downloaded in v0.1.0 (images appear as links, attachments as names).
- Public comments are not available from the anonymous endpoint, so they are not included.
- HackerOne's endpoints are **undocumented** and can change without notice; PwnReader reports this
  explicitly instead of failing silently.
- Network requests cannot be cancelled once started (they do have timeouts).

## Develop

```bash
luajit tests/run.lua                 # or: pip install lupa && python scripts/run_tests_lupa.py
python scripts/package.py            # -> dist/pwnreader-<version>.zip
```

See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## License

MIT, see [LICENSE](LICENSE). Third-party references and attributions: [docs/REFERENCES.md](docs/REFERENCES.md).
Report content belongs to its authors and to HackerOne; PwnReader only displays what HackerOne publishes.
