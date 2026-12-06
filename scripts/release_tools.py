#!/usr/bin/env python3
"""PwnReader release tooling (development/CI only; nothing here runs on the Kindle).

Single place for every release rule so CI, the release workflow and local use agree:

  semver <tag>                      validate a tag; print key=value lines (version, prerelease)
  check-version [--tag T]           config.lua / _meta.lua / CHANGELOG / tag consistency
                [--release]         (--release: stricter rules for publishing)
  bump <version>                    update the version in config.lua and _meta.lua
  release-notes <version>           print release notes extracted from CHANGELOG.md
  build <version>                   deterministic ZIP + SHA-256 (+ validation)
  validate-artifact <zip> <version> structure/integrity/safety checks on a built ZIP
  validate-release <dir> <version>  ZIP + .sha256 + release-manifest.json agree (updater contract)
  security-check                    forbidden Lua constructs and workflow hardening rules

Source of truth for the plugin version: `VERSION` in pwnreader.koplugin/pwnreader/config.lua.
`_meta.lua` carries a copy (checked here, updated by `bump`).

Standard library only.
"""
import argparse
import hashlib
import os
import re
import stat
import sys
import zipfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PLUGIN_DIR = "pwnreader.koplugin"
CONFIG_REL = f"{PLUGIN_DIR}/pwnreader/config.lua"
META_REL = f"{PLUGIN_DIR}/_meta.lua"
ASSET_PREFIX = "PwnReader"

# Official SemVer 2.0.0 grammar (no build metadata: it is not meaningful for tags/files here).
SEMVER_RE = re.compile(
    r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)"
    r"(?:-((?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(?:\.(?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*))?$"
)
CONFIG_VERSION_RE = re.compile(r'^\s*(?:local\s+)?VERSION\s*=\s*"([^"]+)"', re.M)
DATA_SCHEMA_RE = re.compile(r"^\s*DATA_SCHEMA\s*=\s*(\d+)", re.M)
MANIFEST_NAME = "release-manifest.json"
MANIFEST_SCHEMA = 1
META_VERSION_RE = re.compile(r'^\s*version\s*=\s*"([^"]+)"', re.M)


class ToolError(Exception):
    """A violated release rule. The message is shown to the maintainer as-is."""


# --------------------------------------------------------------------------- helpers
def read_text(path):
    with open(path, "r", encoding="utf-8", newline="") as f:
        return f.read()


def write_text(path, text):
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)


def parse_semver(version):
    """Return (major, minor, patch, prerelease|None) or raise ToolError."""
    m = SEMVER_RE.match(version or "")
    if not m:
        raise ToolError(f"not a valid SemVer version: {version!r}")
    return int(m.group(1)), int(m.group(2)), int(m.group(3)), m.group(4)


def parse_tag(tag):
    if not tag or not tag.startswith("v"):
        raise ToolError(f"tag must start with 'v': {tag!r}")
    return tag[1:], parse_semver(tag[1:])[3] is not None


def config_version(root):
    m = CONFIG_VERSION_RE.search(read_text(os.path.join(root, CONFIG_REL)))
    if not m:
        raise ToolError(f"VERSION not found in {CONFIG_REL}")
    return m.group(1)


def meta_version(root):
    m = META_VERSION_RE.search(read_text(os.path.join(root, META_REL)))
    return m.group(1) if m else None


def asset_names(version):
    zip_name = f"{ASSET_PREFIX}-v{version}.zip"
    return zip_name, zip_name + ".sha256"


def data_schema(root):
    m = DATA_SCHEMA_RE.search(read_text(os.path.join(root, CONFIG_REL)))
    if not m:
        raise ToolError(f"DATA_SCHEMA not found in {CONFIG_REL}")
    return int(m.group(1))


def manifest_dict(version, zip_name, digest, size, schema):
    """The distribution contract read by the on-device updater (pwnreader/services/update_service.lua)."""
    return {"schema": MANIFEST_SCHEMA, "plugin": "pwnreader", "version": version, "zip": zip_name,
            "sha256": digest, "size": size, "data_schema": schema}


def write_manifest(path, manifest):
    import json
    write_text(path, json.dumps(manifest, indent=2, sort_keys=True) + "\n")


# --------------------------------------------------------------------------- changelog
def changelog_section(root, version):
    """Return (heading_suffix, body) for `## [version]`, or raise ToolError."""
    text = read_text(os.path.join(root, "CHANGELOG.md")).replace("\r\n", "\n")
    head = re.search(r"^## \[" + re.escape(version) + r"\][ \t]*(.*)$", text, re.M)
    if not head:
        raise ToolError(f"CHANGELOG.md has no '## [{version}]' entry")
    rest = text[head.end():]
    nxt = re.search(r"^## \[", rest, re.M)
    body = (rest[:nxt.start()] if nxt else rest).strip("\n")
    if not body.strip():
        raise ToolError(f"CHANGELOG.md entry for {version} is empty")
    return head.group(1).strip(), body


def has_validation(body):
    return re.search(r"^### Validation\b", body, re.M) is not None


# --------------------------------------------------------------------------- check-version
def check_version(root, tag=None, release=False):
    problems = []
    cfg = config_version(root)
    try:
        parse_semver(cfg)
    except ToolError as e:
        problems.append(f"config.lua: {e}")
    meta = meta_version(root)
    if meta is None:
        problems.append(f"{META_REL} has no `version = \"...\"` field")
    elif meta != cfg:
        problems.append(f"version mismatch: config.lua={cfg} but _meta.lua={meta}")
    if tag is not None:
        try:
            tag_version, _ = parse_tag(tag)
            if tag_version != cfg:
                problems.append(f"tag {tag} does not match plugin version {cfg}")
        except ToolError as e:
            problems.append(str(e))
    if release:
        try:
            _, body = changelog_section(root, cfg)
            _, prerelease = parse_tag("v" + cfg)
            if not prerelease and not has_validation(body):
                problems.append(
                    f"CHANGELOG [{cfg}] has no '### Validation' subsection: a stable release requires "
                    "the recorded physical-Kindle approval")
        except ToolError as e:
            problems.append(str(e))
    if problems:
        raise ToolError("\n".join(problems))
    return cfg


# --------------------------------------------------------------------------- bump
def bump(root, version):
    parse_semver(version)
    cfg_path = os.path.join(root, CONFIG_REL)
    cfg = read_text(cfg_path)
    new_cfg, n = CONFIG_VERSION_RE.subn(
        lambda m: m.group(0).replace(m.group(1), version), cfg, count=1)
    if n != 1:
        raise ToolError("could not update VERSION in config.lua")
    write_text(cfg_path, new_cfg)

    meta_path = os.path.join(root, META_REL)
    meta = read_text(meta_path)
    if META_VERSION_RE.search(meta):
        meta = META_VERSION_RE.sub(lambda m: m.group(0).replace(m.group(1), version), meta, count=1)
    else:
        meta = re.sub(r'(^\s*fullname\s*=\s*"[^"]*",?\s*\n)', r'\1    version = "' + version + '",\n',
                      meta, count=1, flags=re.M)
        if not META_VERSION_RE.search(meta):
            raise ToolError("could not add version to _meta.lua")
    write_text(meta_path, meta)
    check_version(root)  # re-validates the two files agree


# --------------------------------------------------------------------------- release notes
INSTALL_NOTES = """\
## Installation

1. Download `{zip}` and `{sha}` from the assets below.
2. Verify the download: `sha256sum -c {sha}` (the checksum detects corruption; it is not a signature).
3. Unzip it. You get a folder named `pwnreader.koplugin`.
4. Copy that folder into KOReader's `plugins/` directory (typically `/mnt/us/koreader/plugins/`; confirm on your device) and restart KOReader.
5. Menu: Tools > More tools > **PwnReader**.

Updating: delete the old `pwnreader.koplugin` folder, copy the new one, restart. Downloaded reports live in KOReader's data directory (`pwnreader/`), outside the plugin folder, so they are kept. Rollback: install an earlier release the same way. Details: [docs/INSTALLATION.md](https://github.com/{repo}/blob/{tag}/docs/INSTALLATION.md) and [docs/RELEASING.md](https://github.com/{repo}/blob/{tag}/docs/RELEASING.md).
"""


def release_notes(root, version, repo="thebinario/PwnReader"):
    suffix, body = changelog_section(root, version)
    _, prerelease = parse_tag("v" + version)
    zip_name, sha_name = asset_names(version)
    out = [f"# PwnReader v{version}", ""]
    if suffix:
        out += [f"_{suffix.strip('-– ').strip()}_", ""]
    if prerelease:
        out += ["> **Pre-release.** Not a stable version. It has been approved on a physical Kindle only if the "
                "Validation section below says so.", ""]
    out += [body, ""]
    if not has_validation(body):
        out += ["### Validation", "No physical-device validation is recorded for this release.", ""]
    out += [INSTALL_NOTES.format(zip=zip_name, sha=sha_name, repo=repo, tag="v" + version)]
    return "\n".join(out)


# --------------------------------------------------------------------------- build
FIXED_EPOCH = 1767225600  # 2026-01-01T00:00:00Z when SOURCE_DATE_EPOCH is not provided
EXCLUDED_DIRS = {".git", "__pycache__", "tests", "fixtures", "node_modules", ".tmp"}
EXCLUDED_SUFFIXES = (".tmp", ".bak", ".swp", ".orig", ".rej", ".log", ".pyc")
EXCLUDED_NAMES = {".DS_Store", "Thumbs.db"}
ALLOWED_SUFFIXES = (".lua",)
ALLOWED_TOP_FILES = {"LICENSE"}


def _zip_time(epoch):
    import time
    t = time.gmtime(max(epoch, 315532800))  # ZIP cannot represent dates before 1980
    return (t.tm_year, t.tm_mon, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec - t.tm_sec % 2)


def collect_plugin_files(source):
    """Return sorted [(archive_path, absolute_path)] for the plugin, applying the allowlist."""
    base = os.path.join(source, PLUGIN_DIR)
    if not os.path.isdir(base):
        raise ToolError(f"{PLUGIN_DIR}/ not found under {source}")
    found = []
    for dirpath, dirnames, filenames in os.walk(base):
        dirnames[:] = sorted(d for d in dirnames if d not in EXCLUDED_DIRS and not d.startswith("."))
        for name in sorted(filenames):
            if name in EXCLUDED_NAMES or name.endswith(EXCLUDED_SUFFIXES) or name.startswith("."):
                continue
            abspath = os.path.join(dirpath, name)
            if os.path.islink(abspath):
                raise ToolError(f"symbolic link not allowed in plugin: {abspath}")
            rel = os.path.relpath(abspath, source).replace(os.sep, "/")
            if not name.endswith(ALLOWED_SUFFIXES) and name not in ALLOWED_TOP_FILES:
                raise ToolError(f"unexpected non-Lua file in plugin (refusing to ship it): {rel}")
            found.append((rel, abspath))
    return sorted(found)


def build(source, version, out_dir, legacy=False):
    parse_semver(version)
    source = os.path.abspath(source)
    cfg = config_version(source)
    if cfg != version:
        raise ToolError(f"source plugin version is {cfg}, requested {version}")
    if not legacy:
        check_version(source)
    epoch = int(os.environ.get("SOURCE_DATE_EPOCH", FIXED_EPOCH))
    zip_name, sha_name = asset_names(version)
    os.makedirs(out_dir, exist_ok=True)
    zip_path, sha_path = os.path.join(out_dir, zip_name), os.path.join(out_dir, sha_name)

    entries = []
    for arc, path in collect_plugin_files(source):
        with open(path, "rb") as f:
            data = f.read()
        if arc.endswith(".lua"):
            data = data.replace(b"\r\n", b"\n")  # identical bytes regardless of checkout line endings
        entries.append((arc, data))
    license_path = os.path.join(source, "LICENSE")
    if os.path.isfile(license_path):  # preserve the license notice inside the shipped folder
        with open(license_path, "rb") as f:
            entries.append((f"{PLUGIN_DIR}/LICENSE", f.read().replace(b"\r\n", b"\n")))
    entries.sort(key=lambda e: e[0])

    tmp = zip_path + ".partial"
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_STORED) as z:
        for arc, data in entries:
            info = zipfile.ZipInfo(arc, _zip_time(epoch))
            info.compress_type = zipfile.ZIP_STORED
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | 0o644) << 16
            z.writestr(info, data, compress_type=zipfile.ZIP_STORED)
    os.replace(tmp, zip_path)

    validate_artifact(zip_path, version, legacy=legacy)
    digest = sha256_file(zip_path)
    write_text(sha_path, f"{digest}  {zip_name}\n")
    if not legacy:
        write_manifest(os.path.join(out_dir, MANIFEST_NAME),
                       manifest_dict(version, zip_name, digest, os.path.getsize(zip_path), data_schema(source)))
    return zip_path, sha_path, digest


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


# --------------------------------------------------------------------------- artifact validation
REQUIRED_FILES = [
    f"{PLUGIN_DIR}/_meta.lua",
    f"{PLUGIN_DIR}/main.lua",
    f"{PLUGIN_DIR}/pwnreader/config.lua",
    f"{PLUGIN_DIR}/pwnreader/app.lua",
    f"{PLUGIN_DIR}/LICENSE",
]
REQUIRED_DIRS = ["core", "domain", "providers", "services", "exporters", "ui"]
FORBIDDEN_SEGMENTS = {".git", "tests", "fixtures", "node_modules", "__pycache__", "docs", "scripts", "dist", ".github"}
SECRET_PATTERNS = [
    re.compile(rb"ghp_[A-Za-z0-9]{20,}"), re.compile(rb"github_pat_[A-Za-z0-9_]{20,}"),
    re.compile(rb"gho_[A-Za-z0-9]{20,}"), re.compile(rb"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(rb"AKIA[0-9A-Z]{16}"),
]
MAX_ENTRY_BYTES = 1024 * 1024
MAX_TOTAL_BYTES = 5 * 1024 * 1024


def validate_artifact(zip_path, version, legacy=False):
    problems = []
    if not os.path.isfile(zip_path):
        raise ToolError(f"artifact not found: {zip_path}")
    expected_name = asset_names(version)[0]
    if os.path.basename(zip_path) != expected_name:
        problems.append(f"file name {os.path.basename(zip_path)!r} should be {expected_name!r}")
    try:
        z = zipfile.ZipFile(zip_path)
    except zipfile.BadZipFile as e:
        raise ToolError(f"not a valid ZIP: {e}")
    with z:
        bad = z.testzip()
        if bad:
            problems.append(f"corrupt entry: {bad}")
        infos = z.infolist()
        names = [i.filename for i in infos]
        seen, seen_lower = set(), set()
        total = 0
        for i in infos:
            n = i.filename
            if n in seen or n.lower() in seen_lower:
                problems.append(f"duplicate entry: {n}")
            seen.add(n); seen_lower.add(n.lower())
            parts = n.split("/")
            if n.startswith("/") or "\\" in n or ".." in parts or "\x00" in n or re.match(r"^[A-Za-z]:", n):
                problems.append(f"unsafe path: {n!r}")
            if parts[0] != PLUGIN_DIR:
                problems.append(f"entry outside {PLUGIN_DIR}/: {n}")
            if FORBIDDEN_SEGMENTS & set(parts[:-1]) or any(p.startswith(".") for p in parts):
                problems.append(f"forbidden path: {n}")
            mode = (i.external_attr >> 16) & 0xFFFF
            if stat.S_ISLNK(mode):
                problems.append(f"symbolic link: {n}")
            if i.is_dir():
                problems.append(f"directory entry (not needed): {n}")
                continue
            if i.compress_type != zipfile.ZIP_STORED:
                problems.append(f"entry is compressed (the on-device updater only reads STORE): {n}")
            base = parts[-1]
            if not (base.endswith(ALLOWED_SUFFIXES) or (len(parts) == 2 and base in ALLOWED_TOP_FILES)):
                problems.append(f"disallowed file type: {n}")
            if base.endswith(EXCLUDED_SUFFIXES) or base in EXCLUDED_NAMES or base.startswith(".env"):
                problems.append(f"development/temp file: {n}")
            if i.file_size > MAX_ENTRY_BYTES:
                problems.append(f"entry too large: {n}")
            total += i.file_size
            data = z.read(i)
            for pat in SECRET_PATTERNS:
                if pat.search(data):
                    problems.append(f"possible secret in {n}")
        if total > MAX_TOTAL_BYTES:
            problems.append("archive expands beyond the size limit")
        for req in REQUIRED_FILES:
            if req not in seen:
                problems.append(f"missing required file: {req}")
        for d in REQUIRED_DIRS:
            if not any(n.startswith(f"{PLUGIN_DIR}/pwnreader/{d}/") for n in names):
                problems.append(f"missing module directory: pwnreader/{d}/")
        # Packaged version must match the requested one.
        try:
            cfg = CONFIG_VERSION_RE.search(z.read(CONFIG_REL).decode("utf-8"))
            if not cfg or cfg.group(1) != version:
                problems.append(f"packaged config.lua version is {cfg.group(1) if cfg else None}, expected {version}")
            meta = META_VERSION_RE.search(z.read(META_REL).decode("utf-8"))
            if meta is None and not legacy:
                problems.append("packaged _meta.lua has no version field")
            elif meta is not None and meta.group(1) != version:
                problems.append(f"packaged _meta.lua version is {meta.group(1)}, expected {version}")
        except KeyError:
            pass  # already reported as missing required file
    if problems:
        raise ToolError("artifact validation failed:\n  - " + "\n  - ".join(problems))
    return True


def validate_release_dir(dist, version):
    """Check the published trio (ZIP, .sha256, manifest) against each other: the updater's contract."""
    import json
    zip_name, sha_name = asset_names(version)
    zip_path = os.path.join(dist, zip_name)
    validate_artifact(zip_path, version)
    digest = sha256_file(zip_path)
    expected_sha = f"{digest}  {zip_name}\n"
    sha_path = os.path.join(dist, sha_name)
    if not os.path.isfile(sha_path) or read_text(sha_path) != expected_sha:
        raise ToolError(f"{sha_name} is missing or does not match {zip_name}")
    man_path = os.path.join(dist, MANIFEST_NAME)
    if not os.path.isfile(man_path):
        raise ToolError(f"{MANIFEST_NAME} is missing")
    try:
        manifest = json.loads(read_text(man_path))
    except ValueError as e:
        raise ToolError(f"{MANIFEST_NAME} is not valid JSON: {e}")
    with zipfile.ZipFile(zip_path) as z:
        m = DATA_SCHEMA_RE.search(z.read(CONFIG_REL).decode("utf-8"))
    if not m:
        raise ToolError("DATA_SCHEMA missing from the packaged config.lua")
    want = manifest_dict(version, zip_name, digest, os.path.getsize(zip_path), int(m.group(1)))
    if manifest != want:
        raise ToolError(f"{MANIFEST_NAME} does not match the artifacts:\n  have {manifest}\n  want {want}")
    return True


# --------------------------------------------------------------------------- security check
FORBIDDEN_LUA = [
    (re.compile(r"\bloadstring\s*\("), "loadstring (code execution)"),
    (re.compile(r"\bos\.execute\s*\("), "os.execute (command execution)"),
    (re.compile(r"\bio\.popen\s*\("), "io.popen (command execution)"),
    (re.compile(r"\bdofile\s*\("), "dofile (code execution)"),
    (re.compile(r"\bsetfenv\s*\("), "setfenv"),
    (re.compile(r"verify\s*=\s*[\"']none[\"']"), "TLS verification disabled"),
]
USES_RE = re.compile(r"^\s*-?\s*uses:\s*([^\s#]+)", re.M)
SHA_PIN_RE = re.compile(r"@[0-9a-f]{40}$")


def _strip_lua_comment_lines(text):
    return "\n".join("" if ln.lstrip().startswith("--") else ln for ln in text.split("\n"))


def security_check(root):
    problems = []
    plugin = os.path.join(root, PLUGIN_DIR)
    for dirpath, _, files in os.walk(plugin):
        for name in files:
            if not name.endswith(".lua"):
                continue
            path = os.path.join(dirpath, name)
            rel = os.path.relpath(path, root).replace(os.sep, "/")
            text = _strip_lua_comment_lines(read_text(path))
            for pat, label in FORBIDDEN_LUA:
                for m in pat.finditer(text):
                    line = text.count("\n", 0, m.start()) + 1
                    problems.append(f"{rel}:{line}: forbidden construct: {label}")
    wf_dir = os.path.join(root, ".github", "workflows")
    if os.path.isdir(wf_dir):
        for name in sorted(os.listdir(wf_dir)):
            if not name.endswith((".yml", ".yaml")):
                continue
            text = read_text(os.path.join(wf_dir, name))
            rel = f".github/workflows/{name}"
            if not re.search(r"^permissions:", text, re.M):
                problems.append(f"{rel}: no top-level `permissions:` block (least privilege)")
            if "pull_request_target" in text:
                problems.append(f"{rel}: pull_request_target is not allowed")
            for m in USES_RE.finditer(text):
                ref = m.group(1)
                if ref.startswith("./"):
                    continue
                if not SHA_PIN_RE.search(ref):
                    problems.append(f"{rel}: action not pinned to a commit SHA: {ref}")
            if re.search(r"\$\{\{\s*github\.event\.(issue|pull_request|comment|head_commit)[^}]*\}\}", text):
                problems.append(f"{rel}: untrusted event data interpolated in the workflow (injection risk)")
            top_perms = re.search(r"^permissions:\s*\n((?:[ \t]+.*\n)+)", text, re.M)
            if top_perms and "write" in top_perms.group(1):
                problems.append(f"{rel}: top-level permissions must not grant write access")
    if problems:
        raise ToolError("security check failed:\n  - " + "\n  - ".join(problems))
    return True


# --------------------------------------------------------------------------- CLI
def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--root", default=ROOT, help="repository root (default: this checkout)")
    sub = p.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("semver"); s.add_argument("tag")
    s = sub.add_parser("check-version"); s.add_argument("--tag"); s.add_argument("--release", action="store_true")
    s = sub.add_parser("bump"); s.add_argument("version")
    s = sub.add_parser("release-notes"); s.add_argument("version"); s.add_argument("--repo", default="thebinario/PwnReader")
    s = sub.add_parser("build"); s.add_argument("version"); s.add_argument("--source"); s.add_argument("--out")
    s.add_argument("--legacy", action="store_true", help="allow a source whose _meta.lua has no version field")
    s = sub.add_parser("validate-artifact"); s.add_argument("zip"); s.add_argument("version"); s.add_argument("--legacy", action="store_true")
    s = sub.add_parser("validate-release"); s.add_argument("dir"); s.add_argument("version")
    sub.add_parser("security-check")
    a = p.parse_args(argv)
    root = os.path.abspath(a.root)
    try:
        if a.cmd == "semver":
            version, pre = parse_tag(a.tag)
            print(f"version={version}\nprerelease={'true' if pre else 'false'}")
        elif a.cmd == "check-version":
            v = check_version(root, a.tag, a.release)
            print(f"version {v}: OK")
        elif a.cmd == "bump":
            bump(root, a.version)
            print(f"version set to {a.version} in config.lua and _meta.lua")
        elif a.cmd == "release-notes":
            sys.stdout.write(release_notes(root, a.version, a.repo))
        elif a.cmd == "build":
            zip_path, sha_path, digest = build(a.source or root, a.version, a.out or os.path.join(root, "dist"), a.legacy)
            print(f"{zip_path}\n{sha_path}\nsha256={digest}")
        elif a.cmd == "validate-artifact":
            validate_artifact(a.zip, a.version, a.legacy)
            print("artifact OK")
        elif a.cmd == "validate-release":
            validate_release_dir(a.dir, a.version)
            print("release artifacts OK (zip, sha256, manifest agree)")
        elif a.cmd == "security-check":
            security_check(root)
            print("security check OK")
    except ToolError as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
