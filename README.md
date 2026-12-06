# PwnReader

**Read. Learn. Pwn.**

A native [KOReader](https://github.com/koreader/koreader) plugin that lets you browse, download and read public
HackerOne vulnerability disclosures offline on an e-ink Kindle. Everything runs on the device, in Lua. There is
no backend, server or companion app.

> **Status: v0.1.0 (MVP), not yet validated on a physical Kindle.**
> Logic is covered by automated tests (see [docs/TESTING.md](docs/TESTING.md)); the on-device checklist in that
> document has not been run yet. Treat the first install as a test.

## What works in v0.1.0

- **Latest Reports**: newest public HackerOne disclosures, paginated 25 at a time ("Load more…").
  Each row shows severity, title, program, bounty and a ✓ if already downloaded.
- **Report details**: metadata, a text preview, and Download / Open / Remove actions.
- **Offline reading**: reports are saved as EPUB and open in KOReader's native reader (fonts, highlights,
  progress and so on all work).
- **Downloaded Reports**: offline library (works without Wi-Fi). Long-press an entry to remove it.

Not implemented yet (and deliberately not shown in the menu): search, filters, categories, bounties ranking,
favorites, history, settings. See [docs/ROADMAP.md](docs/ROADMAP.md).

## Install

Copy `pwnreader.koplugin/` into KOReader's `plugins/` directory and restart KOReader. Details and
troubleshooting: [docs/INSTALLATION.md](docs/INSTALLATION.md).

Menu location: top menu → Tools (gear/wrench tab) → *More tools* → **PwnReader**.

## Limits you should know about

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
